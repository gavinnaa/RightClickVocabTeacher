const MENU_ID = "rightclickvocabteacher-lookup";
const MAX_SELECTION_LENGTH = 80;
const MAX_WORDS = 6;
const LOOKUP_SCHEME = "rightclickvocabteacher://lookup";
const OUTER_NOISE_PATTERN = /^[\s\p{P}\p{S}“”‘’]+|[\s\p{P}\p{S}“”‘’]+$/gu;
const DISALLOWED_SCRIPT_PATTERN = /[\u0370-\u03FF\u0400-\u052F\u0590-\u05FF\u0600-\u06FF\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF]/u;

function normalizeSelection(selectionText) {
  if (typeof selectionText !== "string") {
    return null;
  }

  const outerTrimmed = selectionText.replace(OUTER_NOISE_PATTERN, "");
  const query = outerTrimmed.split(/\s+/u).filter(Boolean).join(" ");

  if (!query || query.length > MAX_SELECTION_LENGTH) {
    return null;
  }

  if (query.split(" ").length > MAX_WORDS) {
    return null;
  }

  return looksLikeEnglishWordOrPhrase(query) ? query : null;
}

function looksLikeEnglishWordOrPhrase(text) {
  let hasASCIIEnglishLetter = false;

  for (const character of text) {
    if (/[A-Za-z]/u.test(character)) {
      hasASCIIEnglishLetter = true;
      continue;
    }

    if (DISALLOWED_SCRIPT_PATTERN.test(character)) {
      return false;
    }

    if (/^(?:\p{Letter}|\s|'|’|-|‐|‑)$/u.test(character)) {
      continue;
    }

    return false;
  }

  return hasASCIIEnglishLetter;
}

function buildLookupURL(selectionText) {
  const selectedText = normalizeSelection(selectionText);
  if (!selectedText) {
    return null;
  }

  return `${LOOKUP_SCHEME}?text=${encodeURIComponent(selectedText)}`;
}

function createContextMenu(chromeApi) {
  chromeApi.contextMenus.removeAll(() => {
    chromeApi.contextMenus.create({
      id: MENU_ID,
      title: "查释义并朗读「%s」",
      contexts: ["selection"]
    });
  });
}

function handleContextMenuClick(chromeApi, info) {
  if (info.menuItemId !== MENU_ID) {
    return;
  }

  const lookupURL = buildLookupURL(info.selectionText);
  if (!lookupURL) {
    return;
  }

  chromeApi.tabs.create({ url: lookupURL, active: false });
}

function registerExtensionHandlers(chromeApi) {
  chromeApi.runtime.onInstalled.addListener(() => createContextMenu(chromeApi));
  chromeApi.runtime.onStartup.addListener(() => createContextMenu(chromeApi));
  chromeApi.contextMenus.onClicked.addListener((info) => handleContextMenuClick(chromeApi, info));
  createContextMenu(chromeApi);
}

if (typeof globalThis.chrome !== "undefined") {
  registerExtensionHandlers(globalThis.chrome);
}

if (typeof module !== "undefined") {
  module.exports = {
    MENU_ID,
    MAX_SELECTION_LENGTH,
    MAX_WORDS,
    buildLookupURL,
    handleContextMenuClick,
    looksLikeEnglishWordOrPhrase,
    normalizeSelection,
    registerExtensionHandlers
  };
}
