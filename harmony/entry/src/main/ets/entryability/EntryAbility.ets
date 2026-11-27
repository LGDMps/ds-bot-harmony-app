import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window, KeyboardAvoidMode } from '@kit.ArkUI';
import { WebHolder } from '../common/WebHolder';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  // The pairing link from DS Bot's Settings -> Phone. It is handed to the page
  // through AppStorage and read there as a #pair= fragment.
  private pendingPairUri: string = '';

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    this.pendingPairUri = this.pairUriOf(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    const uri = this.pairUriOf(want);
    if (uri !== '') {
      this.pendingPairUri = uri;
      AppStorage.setOrCreate<string>('dsbotPairUri', uri);
    }
  }

  private pairUriOf(want: Want): string {
    const uri = want.uri;
    hilog.info(DOMAIN, 'testTag', 'want uri=%{public}s', uri ?? 'none');
    if (uri === undefined) {
      return '';
    }
    // The phone app's code, or a browser link that carries #pair=.
    if (uri.startsWith('dsbot://pair')) {
      return uri;
    }
    if ((uri.startsWith('https://') || uri.startsWith('http://')) && uri.indexOf('#pair=') >= 0) {
      return uri;
    }
    return '';
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    if (this.pendingPairUri !== '') {
      AppStorage.setOrCreate<string>('dsbotPairUri', this.pendingPairUri);
    }
    // The web app's fonts are fixed px; scale its text like the native app does
    // with the system font size.
    const fontScale = this.context.config.fontSizeScale ?? 1;
    hilog.info(DOMAIN, 'testTag', 'font scale=' + fontScale);
    AppStorage.setOrCreate<number>('fontScale', fontScale);
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      // Let the Web view shrink its own viewport with the keyboard (OFFSET +
      // RESIZE_CONTENT). Resizing the whole window leaves a background-coloured
      // gap while the keyboard animates in.
      try {
        windowStage.getMainWindowSync().getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
      } catch (err) {
        hilog.error(DOMAIN, 'testTag', 'Failed to set keyboard avoid mode. Cause: %{public}s', JSON.stringify(err));
      }
    });

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
    // Drop focus and close the sidebar; otherwise they come back on resume
    // (the keyboard would reopen on the focused composer).
    WebHolder.controller?.runJavaScript('window.__dsbotHidden && window.__dsbotHidden()')
      .catch((err: Error) => hilog.warn(DOMAIN, 'testTag', 'hidden hook failed: %{public}s', err.message));
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    AppStorage.setOrCreate<number>('fontScale', newConfig.fontSizeScale ?? 1);
  }
}