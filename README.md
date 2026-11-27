# DS Bot 鸿蒙版外壳（非官方）

把 [DS Bot](https://github.com/Fei-Craft/DS-Bot) 的手机端装进一个很薄的 ArkTS 外壳，让它作为鸿蒙应用跑在你的手机上。手机只负责显示和配对，Bot 仍然全部运行在你自己的电脑上。

**这不是官方应用。** 本项目与 DeepSeek、与 DS Bot 上游项目都没有隶属关系。

| | |
|---|---|
| 目标系统 | HarmonyOS 6.0（API 26） |
| 已验证设备 | 华为 Pura X（折叠外屏 1:1 / 内屏 16:10） |
| 上游基线 | `Fei-Craft/DS-Bot` 0.4.0，commit `7963e66a` |
| 分发状态 | 未上架应用市场，只做侧载 |

## 它是什么

DS Bot 的移动端本来是一个 React Native 应用。把它硬移植到鸿蒙要接 RNOH、还要把 Expo 的原生模块一个个换掉，代价远高于收益。这里选了另一条路：

- **ArkTS 外壳**（`harmony/`，约 480 行）负责窗口、Web 容器、扫码、返回键、键盘避让、状态栏配色；
- **上游 web 前端**（用 `expo export -p web` 导出的离线包）负责全部界面和业务；
- 两者之间只有一个 `javaScriptProxy` 桥和一组 `onInterceptRequest` 的本地文件映射；
- 通信层直接复用上游的 `link/`：WebSocket + Noise 端到端加密，和电脑端配对后收发消息。

好处是界面只需要维护一份，鸿蒙上跑的就是上游同一个前端；代价是外壳必须跟着上游的 DOM 约定做少量适配，这些适配都在 `patches/` 里。

```
手机 (HAP)                          电脑
┌──────────────────────────┐        ┌──────────────────┐
│ ArkTS 外壳               │        │ DS Bot / Host    │
│  ├ Web 容器 + 本地拦截    │        │  ├ 加密中继      │
│  └ JavaScript 桥          │   ws   │  └ Bot 团队      │
│ ArkWeb 里的上游 web 前端 ├────────┤                  │
└──────────────────────────┘        └──────────────────┘
```

## 目录

```
harmony/                    DevEco Studio 工程（Stage 模型，API 26）
  entry/src/main/ets/       外壳：EntryAbility、页面、JS 桥
  entry/src/main/resources/ 图标、文案、web 离线包（构建产物，不入库）
patches/                    相对上游 0.4.0 的改动，构建时打上去（逐条说明见该目录 README）
scripts/
  fetch-upstream.mjs        拉上游并打补丁
  pack-web.mjs              把 web 导出产物塞进 rawfile
docs/
  shell.md                  外壳实现说明：虚拟源、JS 桥、返回键、键盘、深链
```

## 构建

需要 Node.js 22 以上、[DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/) 26 以上（自带 SDK 与 `hdc`），以及一台开了开发者模式的鸿蒙手机。

**1. 取上游并打补丁**

```sh
node scripts/fetch-upstream.mjs          # 默认取到 .upstream/
```

脚本按 `patches/upstream.json` 里钉死的 commit 拉取 `Fei-Craft/DS-Bot`，再依次 `git apply` 三个补丁。

**2. 构建 web 包**

```sh
cd .upstream/mobile
npm ci
npx expo export -p web
```

**3. 塞进工程**

```sh
node scripts/pack-web.mjs .upstream/mobile/dist
```

它会把产物复制到 `harmony/entry/src/main/resources/rawfile/web/`，并注入一段去掉浏览器输入框焦点框的样式。

**4. 打包并安装**

```sh
set JAVA_HOME=C:\Program Files\Huawei\DevEco Studio\jbr
set DEVECO_SDK_HOME=C:\Program Files\Huawei\DevEco Studio\sdk
cd harmony
hvigorw.bat --mode module -p product=default -p module=entry@default assembleHap --no-daemon
hdc install -r entry\build\default\outputs\default\entry-default-signed.hap
```

也可以直接用 DevEco Studio 打开 `harmony/` 跑。

## 侧载与签名

鸿蒙不允许裸装未签名应用。DevEco 的自动签名会生成一份绑定本机设备 UDID 的调试证书：

- 未实名账号：有效期约 **14 天**；
- 已完成个人实名认证：约 **180 天**；
- 到期后应用会被系统拦下，重新签名覆盖安装即可恢复。

**保持包名（`io.github.lgdmps.dsbotharmony`）和 `.p12` 不变**，覆盖安装可以保留配对数据，不需要重新扫码。`.p12`、`.p7b` 和 `harmony/.sign/` 已在 `.gitignore` 里，请自己离线备份。

折叠屏外屏默认有白名单，未上架应用合盖后不会出现在外屏，需要在 `设置 → 系统和更新 → 开发人员选项` 里打开「外屏应用调试」。

## 已知限制

- **依赖上游中继。** 外壳把内容挂在 `https://relay.dsbot.app` 这个源上，因为中继只接受该源的 WebSocket Origin。这意味着本应用消耗的是上游作者的中继带宽，上游一改域名就会失效。
- **只能装在 HarmonyOS 6 上。** `compatibleSdkVersion` 钉在 `26.0.0`，因为开发机 SDK 是 26.0.1 而真机是 26.0.0，用 26.0.1 会报设备版本过旧。
- **未上架。** 没有备案、没有发布签名、也没有走华为的审核流程。
- **Web 调试常开。** `setWebDebuggingAccess(true)` 目前是写死的，方便 `chrome://inspect`；如果要发布，必须先关掉。
- **只在 Pura X 上验证过**，其他机型的形态切换和外屏行为没有测。

## 参与

Issue 和 PR 都欢迎。改 `patches/` 里的补丁而不是直接改 `.upstream/`，否则重新拉取时会被覆盖。

提交前跑一次隐私自查，它会扫出本机绝对路径、证书密码、令牌、内网地址和手机号：

```sh
pwsh -File scripts/check-privacy.ps1
```

## 许可证

Apache License 2.0，见 [LICENSE](LICENSE)。上游 DS Bot、图标的来源和新增依赖的归属见 [NOTICE](NOTICE)。

英文说明见 [README.en.md](README.en.md)。
