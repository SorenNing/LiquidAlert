# LiquidAlert

为 iOS 的 `UIAlertControllerStyleAlert` 移植 [GlassDialog Alert](https://github.com/bilalgursen/liquid-glass/tree/ce60ac1563d41a28db965233eeb793e6608b7774)（MIT，详见 `LICENSE-GlassDialog`）。

- 卡片宽 `min(328pt, 安全区宽−32pt)`，默认圆角 34pt、描边 0.80pt。标题居中，正文左右 22pt，按钮左右 14pt、高 50pt、间距 10pt、字号 17pt；高度随内容变化，超出安全区可滚动。取消在逻辑顺序首位，主操作尾随；长按钮自动改为竖排。
- UIKit 只呈现原控制器。仅在首帧前已有可用呈现容器时，才加入自定义视图并遮住原卡片，不在 `viewDidAppear:` 补挂、不向 window 加视图。按钮交回原控制器的动作处理路径，不手动补发 App 回调。
- 呈现前的窗口快照只用于 Metal 材质，不覆盖窗口。Metal 或快照不可用时，同一布局回退到 UIKit 实时超薄模糊。
- App 内优先使用完整样式。对于带输入框、UIKit 自身的弹窗子类，或未能在首帧前安装完整样式的居中弹窗，若识别到唯一原生模糊卡片，只改超薄材质、圆角和描边；保留原生尺寸、按钮、键盘和退场。第三方自绘弹窗、底部操作菜单及辅助功能模式仍保持原样。
- **桌面弹窗外观为实验功能，默认关闭。** 单独使用 `_SBAlertController` 的布局入口，仅允许 SpringBoard 自身发起、类型匹配的通知型居中弹窗，只改原生卡片外观。未知来源、系统权限、锁屏/共享等其他路径保持原样。不安装 App 的呈现/退场钩子。
- 普通无根 `iphoneos-arm64` 与 RootHide `iphoneos-arm64e`；iOS 15+。视觉和交互以实际设备为准。

署名：Ning&Bilal Abdullah Gürşen
