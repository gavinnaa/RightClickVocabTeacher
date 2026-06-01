#!/usr/bin/env python3
"""Build a TSV lexicon from a Princeton WordNet dict directory.

Usage:
  Scripts/build-wordnet-lexicon.py /path/to/WordNet-3.0/dict \
    Sources/RightClickVocabTeacherCore/Resources/WordNetLexicon.tsv
"""

from __future__ import annotations

import argparse
import re
from pathlib import Path


POS_FILES = {
    "noun": "noun",
    "verb": "verb",
    "adj": "adjective",
    "adv": "adverb",
}

SOURCE_NAME = "Princeton WordNet 3.0"
MAX_DEFINITIONS_PER_TERM = 4


def normalize_space(value: str) -> str:
    return re.sub(r"\s+", " ", value).strip()


def clean_field(value: str) -> str:
    return normalize_space(value.replace("\t", " ").replace("\n", " "))


def split_gloss(gloss: str) -> tuple[str, str]:
    parts = [part.strip() for part in gloss.split(";") if part.strip()]
    definitions: list[str] = []
    examples: list[str] = []

    for part in parts:
        if part.startswith('"') and part.endswith('"'):
            examples.append(part.strip('"'))
        else:
            definitions.append(part.strip('"'))

    return clean_field("; ".join(definitions)), clean_field("; ".join(examples[:2]))


def parse_data_file(path: Path, part_of_speech: str) -> dict[str, list[tuple[str, str]]]:
    entries: dict[str, list[tuple[str, str]]] = {}

    for raw_line in path.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("  "):
            continue

        body, _, gloss = raw_line.partition("|")
        if not gloss:
            continue

        fields = body.split()
        if len(fields) < 5:
            continue

        try:
            word_count = int(fields[3], 16)
        except ValueError:
            continue

        words: list[str] = []
        cursor = 4
        for _ in range(word_count):
            if cursor >= len(fields):
                break
            word = fields[cursor].replace("_", " ")
            words.append(clean_field(word))
            cursor += 2

        definition, example = split_gloss(gloss)
        if not definition:
            continue

        for word in words:
            if not word:
                continue
            entries.setdefault(word.lower(), []).append((part_of_speech, definition, example))

    return entries


def merge_entries(dict_dir: Path) -> dict[str, list[tuple[str, str, str]]]:
    merged: dict[str, list[tuple[str, str, str]]] = {}

    for suffix, part_of_speech in POS_FILES.items():
        data_path = dict_dir / f"data.{suffix}"
        if not data_path.exists():
            raise FileNotFoundError(f"Missing WordNet data file: {data_path}")

        parsed_entries = parse_data_file(data_path, part_of_speech)
        for term, definitions in parsed_entries.items():
            merged.setdefault(term, []).extend(definitions)

    return merged


def write_tsv(entries: dict[str, list[tuple[str, str, str]]], output_path: Path) -> None:
    output_path.parent.mkdir(parents=True, exist_ok=True)

    with output_path.open("w", encoding="utf-8", newline="") as file:
        file.write("\t".join([
            "# term",
            "aliases",
            "partOfSpeech",
            "englishDefinition",
            "chineseDefinition",
            "example",
            "sourceName",
        ]) + "\n")

        for term in sorted(entries):
            definitions = entries[term][:MAX_DEFINITIONS_PER_TERM]
            part_of_speech = ", ".join(dict.fromkeys(item[0] for item in definitions))
            english_definition = " / ".join(item[1] for item in definitions)
            examples = [item[2] for item in definitions if item[2]]
            example = " / ".join(examples[:2])
            file.write("\t".join([
                term,
                "",
                part_of_speech,
                english_definition,
                "",
                example,
                SOURCE_NAME,
            ]) + "\n")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("dict_dir", type=Path)
    parser.add_argument("output_path", type=Path)
    args = parser.parse_args()

    entries = merge_entries(args.dict_dir)
    write_tsv(entries, args.output_path)
    print(f"Wrote {len(entries)} WordNet terms to {args.output_path}")


if __name__ == "__main__":
    main()
