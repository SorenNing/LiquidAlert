# LiquidAlert 0.2.5

为 iOS 的 `UIAlertControllerStyleAlert` 提供液态玻璃外观。0.2.5 将材质替换为基于 TheseusMenu 1.2 适配的 GlassPlatter，使用 UIKit 实时模糊，不依赖 Metal，也不截取窗口或屏幕快照。

- **App 内完整样式**保留原有 LiquidAlert 布局尺寸：卡片宽 `min(328pt, 安全区宽−32pt)`，默认圆角 34pt；标题居中，正文左右 22pt，按钮左右 14pt、高 50pt、间距 10pt、字号 17pt。高度随内容变化，超出安全区可滚动。取消在逻辑顺序首位，主操作尾随；长按钮自动改为竖排。
- UIKit 仍呈现原控制器。仅在首帧前已有可用呈现容器时，才加入自定义视图并遮住原卡片，不在 `viewDidAppear:` 补挂、不向 window 加视图。按钮交回原控制器的动作处理路径，不手动补发 App 回调。
- **App 内原生样式**：对于带输入框、UIKit 自身的弹窗子类，或未能在首帧前安装完整样式的居中弹窗，只有在识别到唯一原生卡片时才调整现有卡片表面。保留原生尺寸、按钮、键盘和退场。第三方自绘弹窗、底部操作菜单及辅助功能模式仍保持原样。
- **桌面弹窗外观为实验功能，默认关闭。** 单独使用 `_SBAlertController` 的布局入口，仅允许 SpringBoard 自身发起、类型匹配的通知型居中弹窗，只调整现有原生卡片表面，不替换布局。未知来源、系统权限、锁屏/共享等其他路径保持原样。不安装 App 的呈现/退场钩子。
- 支持的打包目标为普通无根 `iphoneos-arm64` 与 RootHide `iphoneos-arm64e`，最低 iOS 15。新版外观尚未在真机上验证。

## 署名与许可

- **Ning**：LiquidAlert 移植与适配。
- **Bilal Abdullah Gürşen**：[GlassDialog Alert](https://github.com/bilalgursen/liquid-glass/tree/ce60ac1563d41a28db965233eeb793e6608b7774) 原作者，布局来源，MIT（[LICENSE-GlassDialog](LICENSE-GlassDialog)）。
- **Vadim Drobinin**：Theseus 原作者，[GlassPlatter](https://github.com/ning682/GlassPlatter/tree/df6eca8f00abcdd078b1aafc431223388558f706) 边缘与阴影实现的上游来源，Apache 2.0（[LICENSE-GlassPlatter](LICENSE-GlassPlatter)、[NOTICE-GlassPlatter](NOTICE-GlassPlatter)）。
