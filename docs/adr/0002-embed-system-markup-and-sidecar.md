# 嵌入系统内部标记与随航控制器以实现自动点亮设备及自定义小画框

为了同时满足「按下快捷键选完起点后自动点亮默认 iPad（免去每次手动点系统图标）」「在自定义小画框内直接切换其他设备」以及「画完后小画框留在屏幕提供保存、补两笔、放弃等操作」，我们决定关闭 macOS App Sandbox，以本地直接分发应用的形式嵌入系统内部的 `MarkupUI` 与 `AnnotationKit` 随航控制器（`MarkupViewController` + `AKSidecarController`），而非调用无法定制外围按钮且必须手动点击设备图标的公开 `QLPreviewPanel`。

## Consequences

- 应用采用直接打包分发（`.app` / `.dmg`），不上架 Mac App Store。
- 在没有付费 Apple Developer ID 公证的测试阶段，其他用户首次打开下载的安装包时需在 macOS「隐私与安全性」中手动放行一次。
- 系统大版本升级若调整内部控制器方法名，需做一次兼容性适配，并保留手动触发入口作为兜底。
