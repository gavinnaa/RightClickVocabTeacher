# RightClickVocabTeacher

RightClickVocabTeacher（右键英语词汇老师）是一个 macOS 全局 Services 小工具，并附带 Chrome/Edge 浏览器扩展。选中英文单词或短语后，它会用 macOS 内置词典显示释义，并用 Apple 系统语音朗读选中的单词。

## 功能

- 使用 macOS Dictionary Services 查询系统已启用词典。
- 使用 Apple 系统语音朗读，不依赖网络、账号或 API key。
- 弹出轻量窗口展示单词、释义和错误信息。
- 支持重新朗读、复制释义、关闭窗口。
- Chrome/Edge 扩展提供稳定的浏览器右键菜单入口。

## 安装

```bash
Scripts/install.sh
```

安装脚本会构建 release 版本，生成 `.app`，安装到 `~/Applications/RightClickVocabTeacher.app`，并刷新 macOS Services 缓存。

## 使用

1. 在 TextEdit、Safari、Notes 等支持 macOS Services 的应用里选中英文单词，例如 `apple`。
2. 右键打开“服务”或“快速操作”。
3. 点击“查释义并朗读”。

如果菜单项没有出现，请打开“系统设置 > 键盘 > 键盘快捷键 > 服务”，找到 RightClickVocabTeacher 相关服务并启用。不同应用对 Services 的支持不同，因此并不是每个右键菜单都会显示该入口。

## 浏览器里使用

Chrome 和 Edge 有时不会显示 macOS Services 菜单。浏览器里请安装项目附带的扩展：

1. 先运行 `Scripts/install.sh`，确保本机 app 已安装。
2. Chrome 打开 `chrome://extensions`，Edge 打开 `edge://extensions`。
3. 打开“开发者模式”或“开发人员模式”。
4. 点击“加载已解压的扩展程序”。
5. 选择本项目里的 `BrowserExtension` 文件夹。
6. 在网页里选中英文单词，右键点击“查释义并朗读”。

第一次点击时，浏览器可能会询问是否允许打开 `RightClickVocabTeacher.app`，选择允许即可。

## 开发

```bash
swift test
Scripts/build-app.sh
```

构建产物位于：

```text
.build/RightClickVocabTeacher.app
```

## 卸载

```bash
Scripts/uninstall.sh
```

## 限制

- 本项目不会修改 macOS 自带“查询”菜单项，只添加一个系统 Services/快速操作入口。
- 浏览器入口通过 Chrome/Edge 扩展实现，不依赖浏览器是否显示 macOS Services 子菜单。
- 释义内容取决于你本机启用的系统词典。
- 目前只面向英文单词和短语；明显非英文文本会被拒绝。
