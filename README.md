# LiquidAlert

为 iOS 的 `UIAlertControllerStyleAlert` 移植 [GlassDialog Alert](https://github.com/bilalgursen/liquid-glass/tree/ce60ac1563d41a28db965233eeb793e6608b7774)（MIT，详见 `LICENSE-GlassDialog`）。

- 卡片宽 `min(328pt, 安全区宽−32pt)`，默认圆角 34pt、描边 0.80pt。标题居中，正文左右 22pt，按钮左右 14pt、高 50pt、间距 10pt、字号 17pt；高度随内容变化，超出安全区可滚动。取消在逻辑顺序首位，主操作尾随；长按钮自动改为竖排。
- UIKit 只呈现原控制器。仅在首帧前已有可用呈现容器时，才加入自定义视图并遮住原卡片，不在 `viewDidAppear:` 补挂、不向 window 加视图。按钮交回原控制器的动作处理路径，不手动补发 App 回调。
- 呈现前的窗口快照只用于 Metal 材质，不覆盖窗口。Metal 或快照不可用时，同一布局回退到 UIKit 实时超薄模糊。
- **不在 SpringBoard 安装钩子**，桌面弹窗保持原生。私有子类、带输入框、底部操作菜单、辅助功能模式或无法验证关闭方法、拿不到呈现容器时不替换。已有自定义设置不受影响。
- 普通无根 `iphoneos-arm64` 与 RootHide `iphoneos-arm64e`；iOS 15+。视觉和交互以实际设备为准。

署名：Ning&Bilal Abdullah Gürşen
