# 外壳实现

`harmony/entry/src/main/ets/` 一共约 480 行 ArkTS，四个文件：

| 文件 | 职责 |
|---|---|
| `entryability/EntryAbility.ets` | 取配对深链、读系统字号、设置键盘避让模式、退到后台时通知页面 |
| `pages/Index.ets` | 页面本体：Web 容器、请求拦截、JS 桥、扫码、返回键、状态栏 |
| `common/WebHolder.ets` | 持有 `WebviewController`，让 Ability 在后台回调时也能执行 JS |
| `entrybackupability/EntryBackupAbility.ets` | 系统备份扩展，未做定制 |

## 虚拟源与本地文件

web 离线包不打成 `resource://` 直接加载——那样 Vite 的 ES module 会跨域失败白屏。做法是给页面一个正常的 https 源，再把该源的请求拦下来从 `resources/rawfile/web/` 读文件：

```ts
const ORIGIN = 'https://relay.dsbot.app';
const ENTRY = '/web/index.html';
```

`onInterceptRequest` 里判断 URL 前缀，去掉域名后映射成 rawfile 路径，按扩展名给 MIME；文本类资源标记 utf-8。请求的路径没有扩展名时（SPA 的客户端路由）回落到 `index.html`。

**为什么必须是这个域名**：中继只接受 `Origin: https://relay.dsbot.app` 的 WebSocket，换成自造域名会被 403。这是本工程最主要的硬约束，见 README 的「已知限制」。

## JS 桥

`javaScriptProxy` 以 `dsbotBridge` 挂到页面上，暴露五个方法：

| 方法 | 作用 |
|---|---|
| `leaveApp()` | `moveAbilityToBackground()` 退到后台，不杀进程 |
| `backReady()` | 页面告诉外壳「返回逻辑已就绪」，没就绪时返回键交还系统 |
| `scan()` | 拉起系统扫码（Scan Kit） |
| `setBackground(hex)` | 页面把当前主题底色推给外壳 |
| `deviceName()` | 返回 `deviceInfo.marketName`（没有则 `productModel`），配对时显示真机名而不是 “Web browser” |

反方向没有桥：外壳要通知页面时直接 `runJavaScript` 调页面上的全局钩子——`__dsbotBack`、`__dsbotDrawerBack`、`__dsbotScanResult`、`__dsbotHidden`。这些钩子由 `patches/0002` 在 `mobile/App.tsx` 里挂出来。

## 返回键

`onBackPress` 不看页面栈，全部交给页面判断：聊天页打开侧栏、侧栏开着就退到后台、推入的页面先弹栈。页面加载完成前 `backReady` 是 false，返回键仍由系统处理，避免页面没加载就吃掉手势。

## 沉浸式与状态栏

- `setWindowLayoutFullScreen(true)` 让窗口铺到屏幕边缘；
- 监听 `windowSizeChange` 和 `avoidAreaChange`，用 `TYPE_SYSTEM` 避让区算出上下高度，给 Web 容器加 padding，所以页面本身不需要知道状态栏存在；
- 页面通过 `setBackground(hex)` 报底色，外壳据此设置窗口背景色和状态栏/导航条颜色，并按亮度（0.299R + 0.587G + 0.114B < 140）决定图标用白色还是黑色。

窗口背景色一并跟着页面走，是为了盖住键盘上滑动画期间窗口与键盘之间的缝隙。

## 键盘

`EntryAbility` 把应用级键盘避让设为 `KeyboardAvoidMode.OFFSET`，Web 组件用 `WebKeyboardAvoidMode.RESIZE_CONTENT`：窗口整体不再缩小，键盘以覆盖层滑入，Web 的布局视口自己收缩。这样弹起过程中不会出现「页面被压扁又弹回」的抖动。

## 扫码

页面优先用 `getUserMedia` + `jsqr` 做实时相机预览（`patches/0002` 里的 `PairCamera.web.tsx`）。相机不可用时页面调 `dsbotBridge.scan()`，外壳用 `scanBarcode.startScanForResult` 拉系统扫码，结果通过 `window.__dsbotScanResult` 回传；用户取消（错误码 `1000500002`）回传空串。

`module.json5` 申请了 `ohos.permission.CAMERA`，启动时主动请求一次；`onPermissionRequest` 里给网页授予它请求的权限，因为 ArkWeb 默认拒绝网页的所有权限请求。

## 深链

应用注册了 `dsbot://pair`（`module.json5` 的 `skills`）。配对链接从三种途径进来：

1. 冷启动：`onCreate` 取 `want.uri`，经 `AppStorage` 交给页面；
2. 应用已在运行时被拉起：`onNewWant` 走同一条路，页面 `@Watch` 到变化后 `loadUrl`；
3. 系统扫码直接拉起：同样是 `want.uri`。

链接以 `#pair=` 片段拼到入口地址后面交给 web 端，页面配对完成后自己丢掉片段。

## 其他细节

- `onConfirm`：ArkWeb 对 `window.confirm` 默认直接回 false，所以「忘记这台电脑」这类确认框改用原生 `showAlertDialog` 接管。
- 字号：系统字号变化写进 `AppStorage.fontScale`，Web 组件用 `textZoomRatio(fontScale * 100)` 跟随；应用侧 `AppScope/resources/base/profile/configuration.json` 设了 `fontSizeScale: followSystem`，否则鸿蒙应用默认不跟随系统字号。
- 调试：`setWebDebuggingAccess(true)` 是写死的，方便 `chrome://inspect` 连真机。发布前必须去掉。
