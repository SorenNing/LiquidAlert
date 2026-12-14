# LiquidAlert 0.2.6

为符合条件的 UIKit 原生弹窗和 iPhone 操作菜单提供液态玻璃外观。0.2.6 重写了呈现、内容更新和退场流程；外观仍用 LiquidAlert 的 GlassPlatter，不依赖 Metal，也不截取窗口或屏幕。

- **挂载与补挂**：保留 UIKit 原控制器。优先原呈现容器，缺失时尝试原视图已有的父视图。呈现和布局期间可再次尝试；只有替换面板已挂载并可布局后才隐藏原视图，不另起一轮呈现，也不向 `UIWindow` 直接挂视图。
- **布局与输入**：最大宽 328 pt，默认圆角 34 pt；长内容可滚动，操作菜单的普通动作与取消分组。复用原输入框及其委托和事件，出现后请求第一个输入框的焦点，回车通过对应按钮提交。退场恢复输入框层级、约束和原视图。
- **按钮与更新**：同步原动作启用状态。优先由 UIKit 处理原动作；关闭方法不可用时，普通关闭完成后才执行保存的原回调。标题、正文、动作、输入框和外观环境变化会合并更新。
- **桌面外观仍是实验功能，默认关**。开启后，符合条件的桌面弹窗可以进入通用布局，不再只认 SpringBoard 自身 PID。系统权限、账户验证和远程扩展内容保留系统界面。桌面「移除 App」、系统弹窗细分支和稳定性尚未在真机验证；不能据此断言达到 GlassSuiteX 完整覆盖。
- 支持打包目标为普通无根 `iphoneos-arm64` 与 RootHide `iphoneos-arm64e`，最低 iOS 15；在不符合布局或系统版本条件时保留原生界面。

## 署名与许可

- **Ning**：LiquidAlert 移植与适配。
- **Bilal Abdullah Gürşen**：[GlassDialog Alert](https://github.com/bilalgursen/liquid-glass/tree/ce60ac1563d41a28db965233eeb793e6608b7774) 原作者，布局来源，MIT（[LICENSE-GlassDialog](LICENSE-GlassDialog)）。
- **Vadim Drobinin**：Theseus 原作者，[GlassPlatter](https://github.com/ning682/GlassPlatter/tree/df6eca8f00abcdd078b1aafc431223388558f706) 边缘与阴影实现的上游来源，Apache 2.0（[LICENSE-GlassPlatter](LICENSE-GlassPlatter)、[NOTICE-GlassPlatter](NOTICE-GlassPlatter)）。
