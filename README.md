# LiquidAlert 0.2.6

为符合条件的 UIKit 原生弹窗和 iPhone 操作菜单提供液态玻璃外观。0.2.6 重写了呈现、内容更新和退场流程；外观仍用 LiquidAlert 的 GlassPlatter，不依赖 Metal，也不截取窗口或屏幕。

- **挂载与补挂**：保留 UIKit 原控制器。优先原呈现容器，缺失时尝试原视图已有的父视图。呈现和布局期间可再次尝试；只有替换面板已挂载并可布局后才隐藏原视图，不另起一轮呈现，也不向 `UIWindow` 直接挂视图。
- **布局与输入**：最大宽 328 pt，默认圆角 34 pt；长内容可滚动，操作菜单的普通动作与取消分组。复用原输入框及其委托和事件，出现后请求第一个输入框的焦点，回车通过对应按钮提交。退场恢复输入框层级、约束和原视图。
- **按钮与更新**：同步原动作启用状态。优先由 UIKit 处理原动作；关闭方法不可用时，普通关闭完成后才执行保存的原回调。标题、正文、动作、输入框和外观环境变化会合并更新。
- **原生底托分支**：需要保留原生布局、且能唯一识别 UIKit 动作组、标题区、操作区和独立背景时，在背景旁插入不接收触摸的玻璃底托，接入后才隐藏原背景；退出或层级变化时还原。标题、按钮、输入与原有布局保持原位。这是外观接入，不等同于 GlassSuiteX 对特定系统弹窗的原生内容重排；系统权限、账户验证及远程扩展仍保留系统界面。
- **桌面外观仍是实验功能，默认关**。开启后，符合条件的桌面弹窗可以进入通用布局或原生底托分支，不再只认 SpringBoard 自身 PID。桌面「移除 App」实际走哪条路径、是否正常退场，仍需真机验证。
- 支持打包目标为普通无根 `iphoneos-arm64` 与 RootHide `iphoneos-arm64e`，最低 iOS 15；在不符合布局或系统版本条件时保留原生界面。

## 真机确认「移除 App」

安装测试包后，在 LiquidAlert 设置打开「桌面弹窗外观（实验）」和「桌面弹窗路径诊断」，手动重载桌面。在 macOS「控制台」选已连接的 iPhone，过滤子系统 `com.ning.liquidalert` 和类别 `desktop-route`。等待 `hooks-ready` 后，长按一个 App 选「移除 App」，**只点取消，不必删除 App**。同一个 `id` 下：

- `overlay`：挂上完整玻璃面板；`native-glass`：仅接入可逆原生底托。
- `stock`：仍走系统界面，`reason` 说明通用面板为何未接入；若只有 `hooks-ready`，可能该弹窗未经过已挂接的 UIKit 回调。
- `restored`：已执行退场清理；仍须观察是否有双弹窗、闪屏或触控异常。日志不记录标题、正文、输入内容或按钮文字，测完可关掉诊断。

## 署名与许可

- **Ning**：LiquidAlert 移植与适配。
- **Bilal Abdullah Gürşen**：[GlassDialog Alert](https://github.com/bilalgursen/liquid-glass/tree/ce60ac1563d41a28db965233eeb793e6608b7774) 原作者，布局来源，MIT（[LICENSE-GlassDialog](LICENSE-GlassDialog)）。
- **Vadim Drobinin**：Theseus 原作者，[GlassPlatter](https://github.com/ning682/GlassPlatter/tree/df6eca8f00abcdd078b1aafc431223388558f706) 边缘与阴影实现的上游来源，Apache 2.0（[LICENSE-GlassPlatter](LICENSE-GlassPlatter)、[NOTICE-GlassPlatter](NOTICE-GlassPlatter)）。
