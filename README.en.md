# DS Bot for HarmonyOS (unofficial shell)

This puts the [DS Bot](https://github.com/Fei-Craft/DS-Bot) phone app into a thin ArkTS shell so it runs as a HarmonyOS app. The phone only shows the UI and pairs with your computer; the Bot team still runs entirely on that computer.

**Unofficial.** Not affiliated with, endorsed by or supported by DeepSeek or the DS Bot project.

| | |
|---|---|
| Target | HarmonyOS 6.0 (API 26) |
| Tested on | Huawei Pura X (1:1 cover screen and 16:10 inner screen) |
| Upstream base | `Fei-Craft/DS-Bot` 0.4.0, commit `7963e66a` |
| Distribution | Not on AppGallery; side-loaded only |

Chinese documentation: [README.md](README.md).

## How it works

Porting the React Native app to HarmonyOS would mean adopting RNOH and replacing every Expo native module. This project takes the other road:

- an **ArkTS shell** (`harmony/`) owns the window, the web container, barcode scanning, the back key, keyboard avoidance and the status bar colors;
- the **upstream web front end** (`expo export -p web`) owns every screen and all business logic;
- the two talk through one `javaScriptProxy` bridge plus `onInterceptRequest` mapping a virtual origin onto local `rawfile` files;
- the transport is upstream `link/`: WebSocket with a Noise handshake, the same pairing protocol the other clients use.

One UI to maintain, and the phone runs the same front end as upstream. The price is that the shell depends on upstream DOM details, which is what `patches/` adapts.

## Build

You need Node.js 22 or later, [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/) 26 or later, and a HarmonyOS phone with developer mode on.

```sh
node scripts/fetch-upstream.mjs                # clones the pinned upstream commit into .upstream/
cd .upstream/mobile && npm ci && npx expo export -p web
cd ../.. && node scripts/pack-web.mjs .upstream/mobile/dist
```

Then build the HAP:

```sh
set JAVA_HOME=C:\Program Files\Huawei\DevEco Studio\jbr
set DEVECO_SDK_HOME=C:\Program Files\Huawei\DevEco Studio\sdk
cd harmony
hvigorw.bat --mode module -p product=default -p module=entry@default assembleHap --no-daemon
hdc install -r entry\build\default\outputs\default\entry-default-signed.hap
```

## Side-loading

HarmonyOS refuses unsigned apps. DevEco's automatic signing issues a debug certificate bound to the device's UDID — about 14 days without a real-name developer account, about 180 days with one. When it expires the system blocks the app; re-sign and install over it.

Keep the bundle name (`io.github.lgdmps.dsbotharmony`) and your `.p12` stable and an overwrite install keeps the pairing, so you do not have to scan the QR code again. `.p12`, `.p7b` and `harmony/.sign/` are gitignored — back them up yourself.

The cover screen on foldables is allow-listed; turn on "外屏应用调试" in Developer options to see unsigned apps there.

## Known limits

- **Depends on the upstream relay.** The shell serves the bundle from `https://relay.dsbot.app` because the relay only accepts that WebSocket origin. That spends the upstream author's relay bandwidth, and a domain change upstream breaks this app.
- **HarmonyOS 6 only.** `compatibleSdkVersion` is pinned to `26.0.0`.
- **Not published.** No app filing, no release certificate, no AppGallery review.
- **Web debugging is always on.** `setWebDebuggingAccess(true)` is hardcoded and must be removed before any release.
- Verified on one device model only.

## Contributing

Issues and pull requests are welcome. Change the patches under `patches/`, not `.upstream/`, or the next fetch overwrites your work.

Run the privacy check before you commit; it looks for machine paths, certificate passwords, tokens, private addresses and phone numbers:

```sh
pwsh -File scripts/check-privacy.ps1
```

## License

Apache License 2.0; see [LICENSE](LICENSE). Upstream attribution and the added dependency are in [NOTICE](NOTICE).
