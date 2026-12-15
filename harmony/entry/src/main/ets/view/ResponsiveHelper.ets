import { mediaquery } from '@kit.ArkUI';

/** Shared breakpoints (vp) used for tablets, foldables and landscape phones. */
export const MEDIUM_BREAKPOINT_VP: number = 600;
export const WIDE_BREAKPOINT_VP: number = 840;

export const WIDE_LAYOUT_STORAGE_KEY: string = 'wideLayout';

export interface WideLayoutSubscription {
  update: (wide: boolean) => void;
  dispose: () => void;
}

/** Subscribes to the wide-screen media query and mirrors the result into AppStorage. */
export function subscribeWideLayout(onChange: (wide: boolean) => void): WideLayoutSubscription {
  const query: string = '(min-width: ' + WIDE_BREAKPOINT_VP + 'vp)';
  const listener: mediaquery.MediaQueryListener = mediaquery.matchMediaSync(query);
  const handler = (result: mediaquery.MediaQueryResult): void => {
    const wide: boolean = result.matches;
    AppStorage.setOrCreate<boolean>(WIDE_LAYOUT_STORAGE_KEY, wide);
    onChange(wide);
  };
  listener.on('change', handler);
  const initial: boolean = listener.matches;
  AppStorage.setOrCreate<boolean>(WIDE_LAYOUT_STORAGE_KEY, initial);
  onChange(initial);
  return {
    update: (wide: boolean): void => {
      AppStorage.setOrCreate<boolean>(WIDE_LAYOUT_STORAGE_KEY, wide);
    },
    dispose: (): void => {
      listener.off('change', handler);
    }
  };
}
