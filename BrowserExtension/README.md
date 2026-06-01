# Browser Extension

这个扩展为 Chrome 和 Microsoft Edge 添加稳定的浏览器右键菜单入口。

## 安装到 Chrome

1. 先运行项目根目录的 `Scripts/install.sh`，确保 macOS app 已安装。
2. 打开 `chrome://extensions`。
3. 打开右上角“开发者模式”。
4. 点击“加载已解压的扩展程序”。
5. 选择项目里的 `BrowserExtension` 文件夹。

## 安装到 Microsoft Edge

1. 先运行项目根目录的 `Scripts/install.sh`，确保 macOS app 已安装。
2. 打开 `edge://extensions`。
3. 打开“开发人员模式”。
4. 点击“加载解压缩的扩展”。
5. 选择项目里的 `BrowserExtension` 文件夹。

## 使用

在网页里选中英文单词或短语，右键点击“查释义并朗读”。当前支持不超过 80 个字符、最多 6 个英文词的选择内容；明显非英文内容会被忽略。第一次使用时，浏览器可能会询问是否允许打开 `词闪.app`，选择允许即可。

## 开发检查

```bash
node Tests/BrowserExtensionTests/background.test.js
```
