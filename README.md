# LiquidAlert

将 iOS 系统居中弹窗（`UIAlertController` Alert）改造为 **GlassDialog** 风格液态玻璃弹窗。

## 特性
- **Metal 液态玻璃折射着色器**：移植自 `bilalgursen/liquid-glass` `GlassDialog` 光学参数（`blur=10.25`、`tint=0.60`、`frostMix=0.89`、`frostEdge=1.15`、`saturation=1.50`、`bendDepth=0.70`、`bendCurve=12`、`0.3px` 细亮边），仅边缘折射、文字区清晰可读；弹出时单帧渲染驻留，零后台持续耗电。
- **同心圆角与胶囊按钮**：`38pt` 连续圆角外框 + 胶囊按钮（支持破坏性红底白字/红字灰底切换、主/取消按钮系统蓝、常规半透磨砂胶囊与按压轻缩放反馈）。
- **弹性进出动效**：弹出 `0.92 → 1.094 → 1.0` 过冲弹簧，关闭 `1.0 → 0.97` 快速收拢，自动尊重系统“减弱动态效果”。
- **系统原生设置页**：标准 PreferenceLoader `PSListController`，支持开关、参数实时热调与一键弹窗预览。
- **双架构支持**：同时提供普通无根（`iphoneos-arm64`）与 RootHide（`iphoneos-arm64e`）。

## 作者
- Author / Maintainer: `Ning`
