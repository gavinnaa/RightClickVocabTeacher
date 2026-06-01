// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RightClickVocabTeacher",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "RightClickVocabTeacherCore",
            targets: ["RightClickVocabTeacherCore"]
        ),
        .library(
            name: "RightClickVocabTeacherAppSupport",
            targets: ["RightClickVocabTeacherAppSupport"]
        ),
        .executable(
            name: "RightClickVocabTeacher",
            targets: ["RightClickVocabTeacher"]
        )
    ],
    targets: [
        .target(
            name: "RightClickVocabTeacherCore",
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "RightClickVocabTeacherAppSupport",
            dependencies: ["RightClickVocabTeacherCore"]
        ),
        .executableTarget(
            name: "RightClickVocabTeacher",
            dependencies: ["RightClickVocabTeacherAppSupport"]
        ),
        .testTarget(
            name: "RightClickVocabTeacherCoreTests",
            dependencies: ["RightClickVocabTeacherCore"]
        ),
        .testTarget(
            name: "RightClickVocabTeacherAppSupportTests",
            dependencies: ["RightClickVocabTeacherAppSupport"]
        )
    ]
)
