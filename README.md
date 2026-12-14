# LiquidAlert

为 iOS 的 `UIAlertControllerStyleAlert` 移植 [GlassDialog Alert](https://github.com/bilalgursen/liquid-glass/tree/ce60ac1563d41a28db965233eeb793e6608b7774)（MIT，详见 `LICENSE-GlassDialog`）。

- 卡片宽 `min(328pt, 安全区宽−32pt)`，默认圆角 34pt、描边 0.80pt。标题居中，正文左右 22pt，按钮左右 14pt、高 50pt、间距 10pt、字号 17pt；高度随内容变化，超出安全区可滚动。取消在逻辑顺序首位，主操作尾随；长按钮自动改为竖排。
- 在原生弹窗出现前抓取当前窗口一次，不将遮罩或弹窗本身混进玻璃；用同一底图合成 30% 压暗层与 Metal 径向折射、逐采样磨砂和细描边。窗口背景不是实时网页渲染。Metal 资源或前置抓图不可用时，用 UIKit 实时超薄模糊保留同一布局。
- 保留 UIKit 的呈现与关闭流程。带输入框、无法获取原动作回调、开启旁白或减弱透明度时保留系统弹窗。老版本自定义设置仍生效，可在原生设置页恢复默认值。
- 普通无根 `iphoneos-arm64` 与 RootHide `iphoneos-arm64e`；iOS 15+。视觉和交互以实际设备为准。

署名：Ning&Bilal Abdullah Gürşen
