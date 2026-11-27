import { webview } from '@kit.ArkWeb';
import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { abilityAccessCtrl } from '@kit.AbilityKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { WebHolder } from '../common/WebHolder';

const DOMAIN = 0x0000;
const TAG = 'DsBot';
// The offline bundle is served from the relay's own origin, intercepted to
// resources/rawfile/web. It must be this origin, not a made-up one: the relay
// only accepts a WebSocket whose Origin is https://relay.dsbot.app.
const ORIGIN = 'https://relay.dsbot.app';
const ENTRY = '/web/index.html';

function mimeOf(filePath: string): string {
  const dot = filePath.lastIndexOf('.');
  const ext = dot >= 0 ? filePath.substring(dot + 1).toLowerCase() : '';
  switch (ext) {
    case 'html':
      return 'text/html';
    case 'js':
    case 'mjs':
      return 'application/javascript';
    case 'css':
      return 'text/css';
    case 'json':
    case 'map':
      return 'application/json';
    case 'png':
      return 'image/png';
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'svg':
      return 'image/svg+xml';
    case 'ico':
      return 'image/x-icon';
    case 'woff':
      return 'font/woff';
    case 'woff2':
      return 'font/woff2';
    case 'ttf':
      return 'font/ttf';
    default:
      return 'application/octet-stream';
  }
}

function isTextMime(mime: string): boolean {
  return mime.startsWith('text/') || mime === 'application/javascript' || mime === 'application/json';
}

// Exposed to the page as window.dsbotBridge. The page owns the back logic
// (sidebar, navigation, exit) and asks the shell to leave or to scan a pairing
// QR code with the system scanner.
class ShellBridge {
  private readonly onLeave: () => void;
  private readonly onReady: () => void;
  private readonly onScan: () => void;
  private readonly onBackground: (color: string) => void;

  constructor(onLeave: () => void, onReady: () => void, onScan: () => void, onBackground: (color: string) => void) {
    this.onLeave = onLeave;
    this.onReady = onReady;
    this.onScan = onScan;
    this.onBackground = onBackground;
  }

  leaveApp(): void {
    this.onLeave();
  }

  backReady(): void {
    this.onReady();
  }

  scan(): void {
    this.onScan();
  }

  setBackground(color: string): void {
    this.onBackground(color);
  }

  // What the computer shows in its paired-device list. The web build otherwise
  // sends the generic "Web browser".
  deviceName(): string {
    if (deviceInfo.marketName.length > 0) {
      return deviceInfo.marketName;
    }
    if (deviceInfo.productModel.length > 0) {
      return deviceInfo.productModel;
    }
    return 'HarmonyOS phone';
  }
}

@Entry
@Component
struct Index {
  private controller: webview.WebviewController = new webview.WebviewController();
  // The Web view is laid out inside the window's safe area, so the app does not
  // have to know about the status bar or the navigation bar.
  @State private topInset: number = 0;
  @State private bottomInset: number = 0;
  // The app's own page colour, so the safe-area bands match it instead of
  // showing the window background.
  @State private pageBackground: string = '#fcfcfc';
  // True once the window is laid out edge to edge; the Web view is then padded by
  // the system bar heights so the app paints the bars itself.
  @State private immersive: boolean = false;
  // The page URL. A pairing link from the computer is passed to the app as a
  // #pair= fragment; the page pairs and then drops the fragment.
  private initialUrl: string = ORIGIN + '/web/';
  @StorageLink('dsbotPairUri') @Watch('onPairUriChanged') private pendingPair: string = '';
  @StorageLink('fontScale') private fontScale: number = 1;
  @State private backReady: boolean = false;
  private bridge: ShellBridge = new ShellBridge(() => {}, () => {}, () => {}, () => {});

  aboutToAppear(): void {
    WebHolder.controller = this.controller;
    this.bridge = new ShellBridge(
      () => {
        const context = getContext(this) as common.UIAbilityContext;
        context.moveAbilityToBackground().catch((err: Error) => {
          hilog.warn(DOMAIN, TAG, 'move to background failed: %{public}s', err.message);
        });
      },
      () => { this.backReady = true; },
      () => { this.startScan(); },
      (color: string) => {
        this.pageBackground = color;
        this.applySystemBar(color);
      }
    );
    try {
      webview.WebviewController.setWebDebuggingAccess(true);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'setWebDebuggingAccess failed: %{public}s', JSON.stringify(err));
    }
    // The pairing page shows a live camera preview; the app must hold CAMERA
    // before the page's getUserMedia can succeed.
    const atManager = abilityAccessCtrl.createAtManager();
    atManager.requestPermissionsFromUser(getContext(this), ['ohos.permission.CAMERA'])
      .then((result) => {
        hilog.info(DOMAIN, TAG, 'camera permission: ' + JSON.stringify(result.authResults));
      })
      .catch((err: BusinessError) => {
        hilog.warn(DOMAIN, TAG, 'camera permission failed: %{public}s', err.message);
      });
    const pending = AppStorage.get<string>('dsbotPairUri');
    if (pending !== undefined && pending.startsWith('dsbot://pair')) {
      this.initialUrl = this.urlWithPair(pending);
      AppStorage.setOrCreate<string>('dsbotPairUri', '');
    }
    hilog.info(DOMAIN, TAG, 'start url=%{public}s', this.initialUrl);
    this.watchWindow();
  }

  private watchWindow(): void {
    window.getLastWindow(getContext(this)).then((win: window.Window) => {
      win.setWindowLayoutFullScreen(true).then(() => {
        this.immersive = true;
        setTimeout(() => this.readAvoidArea(win), 200);
      }).catch((err: Error) => {
        hilog.warn(DOMAIN, TAG, 'setWindowLayoutFullScreen failed: %{public}s', err.message);
        this.readAvoidArea(win);
      });
      win.on('avoidAreaChange', () => this.readAvoidArea(win));
      win.on('windowSizeChange', () => this.readAvoidArea(win));
    }).catch((err: Error) => {
      hilog.error(DOMAIN, TAG, 'getLastWindow failed: %{public}s', err.message);
    });
  }

  private readAvoidArea(win: window.Window): void {
    try {
      const area = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const top = this.getUIContext().px2vp(area.topRect.height);
      const bottom = this.getUIContext().px2vp(area.bottomRect.height);
      if (this.immersive) {
        this.topInset = top;
        this.bottomInset = bottom;
      }
      hilog.info(DOMAIN, TAG, 'insets top=' + top + ' bottom=' + bottom + ' immersive=' + this.immersive);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'getWindowAvoidArea failed: %{public}s', JSON.stringify(err));
    }
  }

  // Maps a request URL to a path under resources/rawfile, or null when the URL is
  // not ours.
  private rawfilePath(url: string): string | null {
    if (!url.startsWith(ORIGIN + '/')) {
      return null;
    }
    let path = url.substring(ORIGIN.length).split('?')[0].split('#')[0];
    if (path === '/web' || path === '/web/' || path === '/') {
      path = ENTRY;
    }
    return path.substring(1);
  }

  private respond(event: OnInterceptRequestEvent): WebResourceResponse | null {
    const filePath = this.rawfilePath(event.request.getRequestUrl());
    if (filePath === null) {
      return null;
    }
    const mime = mimeOf(filePath);
    try {
      const data = getContext(this).resourceManager.getRawFileContentSync(filePath);
      const response = new WebResourceResponse();
      response.setResponseMimeType(mime);
      if (isTextMime(mime)) {
        response.setResponseEncoding('utf-8');
      }
      response.setResponseData(data.buffer as ArrayBuffer);
      return response;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'rawfile miss: %{public}s', filePath);
      if (filePath.indexOf('.') < 0) {
        return this.indexResponse();
      }
      return null;
    }
  }

  private indexResponse(): WebResourceResponse | null {
    try {
      const data = getContext(this).resourceManager.getRawFileContentSync(ENTRY.substring(1));
      const response = new WebResourceResponse();
      response.setResponseMimeType('text/html');
      response.setResponseEncoding('utf-8');
      response.setResponseData(data.buffer as ArrayBuffer);
      return response;
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'index.html missing: %{public}s', JSON.stringify(err));
      return null;
    }
  }

  private urlWithPair(uri: string): string {
    return ORIGIN + '/web/#pair=' + encodeURIComponent(uri);
  }

  // A pairing link that arrives while the app is already running.
  private onPairUriChanged(): void {
    if (this.pendingPair.length === 0 || !this.pendingPair.startsWith('dsbot://pair')) {
      return;
    }
    const uri = this.pendingPair;
    hilog.info(DOMAIN, TAG, 'pair uri changed: %{public}s', uri);
    AppStorage.setOrCreate<string>('dsbotPairUri', '');
    this.controller.loadUrl(this.urlWithPair(uri));
  }

  // Opens the system scanner. The page receives the text through
  // window.__dsbotScanResult; an empty string means the user cancelled.
  private startScan(): void {
    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.QR_CODE],
      enableMultiMode: false,
      enableAlbum: false
    };
    scanBarcode.startScanForResult(getContext(this), options).then((result: scanBarcode.ScanResult) => {
      const uri = result.originalValue;
      this.notifyScanResult(uri === undefined ? '' : uri);
    }).catch((err: BusinessError) => {
      // 1000500002: the user closed the scanner.
      if (err.code !== 1000500002) {
        hilog.warn(DOMAIN, TAG, 'scan failed: %{public}d %{public}s', err.code, err.message);
      }
      this.notifyScanResult('');
    });
  }

  private notifyScanResult(uri: string): void {
    this.controller.runJavaScript('window.__dsbotScanResult && window.__dsbotScanResult(' + JSON.stringify(uri) + ')')
      .catch((err: Error) => hilog.warn(DOMAIN, TAG, 'scan callback failed: %{public}s', err.message));
  }

  // The page tells us its colour through setBackground whenever the theme
  // changes; the window paints the status and navigation bar bands with it.
  private applySystemBar(hex: string): void {
    const r = parseInt(hex.substring(1, 3), 16);
    const g = parseInt(hex.substring(3, 5), 16);
    const b = parseInt(hex.substring(5, 7), 16);
    const dark = (0.299 * r + 0.587 * g + 0.114 * b) < 140;
    window.getLastWindow(getContext(this)).then((win: window.Window) => {
      // The window shows through the gap while the keyboard animates in; keep it
      // the same colour as the page instead of the default white.
      try {
        win.setWindowBackgroundColor(hex);
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'window background failed: %{public}s', JSON.stringify(err));
      }
      win.setWindowSystemBarProperties({
        statusBarColor: hex,
        statusBarContentColor: dark ? '#FFFFFF' : '#000000',
        navigationBarColor: hex,
        navigationBarContentColor: dark ? '#FFFFFF' : '#000000'
      }).catch((err: Error) => {
        hilog.warn(DOMAIN, TAG, 'system bar failed: %{public}s', err.message);
      });
    }).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, 'getLastWindow failed: %{public}s', err.message);
    });
  }

  build() {
    Column() {
      Web({ src: this.initialUrl, controller: this.controller })
        .width('100%')
        .layoutWeight(1)
        .backgroundColor(this.pageBackground)
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .fileAccess(false)
        .imageAccess(true)
        .zoomAccess(false)
        .keyboardAvoidMode(WebKeyboardAvoidMode.RESIZE_CONTENT)
        .onInterceptRequest((event) => this.respond(event) as WebResourceResponse)
        .javaScriptProxy({
          object: this.bridge,
          name: 'dsbotBridge',
          methodList: ['leaveApp', 'backReady', 'scan', 'setBackground', 'deviceName'],
          controller: this.controller
        })
        .onPermissionRequest((event) => {
          // ArkWeb denies web permissions by default. The page only asks for the
          // camera, and the app-level CAMERA permission was requested above.
          if (event) {
            event.request.grant(event.request.getAccessibleResource());
          }
        })
        .onConfirm((event) => {
          // The page's confirm() (for example "Forget this computer?") needs a
          // native dialog; ArkWeb otherwise answers it immediately.
          if (!event) {
            return false;
          }
          this.getUIContext().showAlertDialog({
            message: event.message,
            primaryButton: {
              value: $r('app.string.cancel'),
              action: () => { event.result.handleCancel(); }
            },
            secondaryButton: {
              value: $r('app.string.ok'),
              action: () => { event.result.handleConfirm(); }
            }
          });
          return true;
        })
        .textZoomRatio(Math.round(Math.max(0.5, Math.min(3, this.fontScale)) * 100))
        .onPageEnd(() => {
          hilog.info(DOMAIN, TAG, 'page loaded, fontScale=' + this.fontScale);
          this.controller.runJavaScript('JSON.stringify({w: innerWidth, h: innerHeight, dpr: devicePixelRatio})')
            .then((value: string) => hilog.info(DOMAIN, TAG, 'viewport %{public}s', value))
            .catch((err: Error) => hilog.warn(DOMAIN, TAG, 'viewport failed: %{public}s', err.message));
        })
        .onErrorReceive((event) => {
          if (event) {
            hilog.error(DOMAIN, TAG, 'load error: %{public}s', event.error.getErrorInfo());
          }
        })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.pageBackground)
    .padding({ top: this.immersive ? this.topInset : 0, bottom: this.immersive ? this.bottomInset : 0 })
  }

  onBackPress(): boolean {
    // The page decides: open the sidebar on Chat, pop a screen, or leave. It
    // reports readiness through dsbotBridge.backReady, so a page that failed to
    // load still lets the system handle back.
    if (!this.backReady) {
      return false;
    }
    this.controller.runJavaScript('window.__dsbotBack && window.__dsbotBack()')
      .catch((err: Error) => hilog.warn(DOMAIN, TAG, 'back failed: %{public}s', err.message));
    return true;
  }
}