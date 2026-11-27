import { webview } from '@kit.ArkWeb';

// The page's WebviewController, kept here so the ability can ask the page to
// reset when the app goes to the background (close the sidebar, drop focus so
// the keyboard does not come back on resume).
export class WebHolder {
  static controller: webview.WebviewController | undefined = undefined;
}
