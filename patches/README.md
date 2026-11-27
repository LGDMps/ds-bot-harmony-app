# 补丁

这三个补丁打在 `Fei-Craft/DS-Bot` 的 0.4.0（commit `7963e66a74f40d23daa288a76cdca72b34e39561`）上，目的是让上游的 web 前端在 ArkWeb 里按手机跑，并且能和电脑配对。

按 `upstream.json` 里的顺序应用，`scripts/fetch-upstream.mjs` 会自动做这件事：

```sh
node scripts/fetch-upstream.mjs
```

手工应用：

```sh
git clone https://github.com/Fei-Craft/DS-Bot.git .upstream
git -C .upstream checkout 7963e66a74f40d23daa288a76cdca72b34e39561
git -C .upstream apply --verbose patches/0001-link-arkweb-pairing.patch
git -C .upstream apply --verbose patches/0002-mobile-web-for-harmony.patch
git -C .upstream apply --verbose patches/0003-mobile-add-jsqr.patch
```

## 0001 link-arkweb-pairing.patch

ArkWeb 把 `dsbot:` 当成私有协议，`new URL()` 解析出来的 `host` 是空的、`pathname` 是 `//pair`。配对串解析要兼容这种形状，否则扫码和粘贴配对码都拿不到参数。改的是 `link/src/pairing.ts`，这段解析逻辑其他客户端也在用，所以只是放宽输入，没有改变原有分支的行为。

## 0002 mobile-web-for-harmony.patch

让 web 端像手机客户端一样工作，而不是像浏览器：

- **配对身份**：web 端也走 `parsePhonePairingInput`，以 `phone` 身份登记（浏览器身份会被中继按 `browser` 处理，很多操作会被拦）。
- **放开客户端白名单**：`gate.web.ts` 不再套用 `BROWSER_ALLOWED`，改 Secret、增删模型服务商、连接器这些操作不再被前端自己挡掉——外壳已经用原生能力承担了本该由原生端做的事。
- **原生桥**：`App.tsx` 暴露 `__dsbotBack`、`__dsbotDrawerBack`、`__dsbotNav` 给外壳的返回键；`__dsbotHidden` 在应用退到后台时收起键盘和侧栏。
- **状态栏配色**：`useNativeBackground` 把页面背景色推给外壳，不再靠截图像素猜。
- **相机**：`PairCamera.web.tsx` 用 `getUserMedia` + `jsqr` 逐帧解码，相机不可用时回退到外壳的 Scan Kit。
- **设备名**：配对时上报真实设备名，而不是 `Web browser`。
- **输入框**：web 的 `textarea` 默认两行、且不会随内容长高。`composer.tsx` 改为测量高度：随内容一行行长高，到 5 行（22px × 5，加 上下各 7px）为止，再多就在框内滚动，和安卓端一致；折叠/展开换了宽度后会重新测量。

## 0003-mobile-add-jsqr.patch

只加一个 `jsqr@^1.4.0` 依赖及其 lock 记录，供 0002 里的相机预览解码。Apache-2.0。

## 维护

改行为请改补丁，不要改 `.upstream/`。重新生成某个补丁时，在上游工作副本里改完导出：

```sh
git -C <worktree> diff -- <paths> > patches/0002-mobile-web-for-harmony.patch
```

改完跑一次 `node scripts/fetch-upstream.mjs` 确认三个补丁仍然干净应用。
