# 爪迹 ClipPawPaw

一款本地运行的 macOS 菜单栏剪贴板工具。

- 自动保存复制过的文本、链接、图片、颜色与文件
- `⌥⌘V` 打开面板，输入即搜，回车/双击粘贴
- 置顶、多选粘贴、临时历史、图片标注、屏幕取字/取色/截图
- 片段库、占位符填充、拖拽排序、Finder 文件夹最近文件
- 标准 i18n：简体中文 / 繁體中文 / English
- 数据只保存在本机，无账号、无许可验证、无遥测

## 构建

```bash
swift build
.build/debug/ClipPawPaw --selftest
./scripts/build-app.sh        # 生成 dist/ClipPawPaw.app 与 dist/ClipPawPaw.dmg
open dist/ClipPawPaw.app
```

Bundle ID：`co.yujie.app.clip-paw-paw`

## 协议

[MIT](LICENSE) © 2026 yujie
