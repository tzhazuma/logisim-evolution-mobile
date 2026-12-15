# Responsive layout, safe areas, accessibility, large fonts and RTL

Scope: primary Android screens (`MainActivity` and `CircDocumentActivity` / `.circ`) and the
matching HarmonyOS screens (`Index` and `CircDocumentPanel`). Secondary editors and the core
algorithms were not changed.

## Android

- **RTL / config stability** (`AndroidManifest.xml`): `android:supportsRtl="true"` was already
  present on `<application>` and is kept. `MainActivity` and `CircDocumentActivity` now declare
  `configChanges="orientation|screenSize|smallestScreenSize|screenLayout|keyboardHidden|uiMode|locale|layoutDirection"`,
  so rotation, window resizing, font/UI mode changes and locale/layout-direction changes do not
  recreate the activity mid-edit.
- **System safe areas** (new `SystemInsetsHelper.java`, used by `MainActivity` and
  `CircDocumentActivity`): applies system bar + display cutout insets as padding on the root view
  (`main_root` / `circ_root`). Uses `WindowInsets.Type.systemBars() | displayCutout()` on API 30+,
  `DisplayCutout` safe insets on API 28–29, and the legacy system window insets on API 26–27,
  preserving the view's original padding. Replaces the previous deprecated listener on
  `android.R.id.content`.
- **Landscape / tablets**: the existing horizontal `HorizontalScrollView` action rows are kept,
  so all action buttons remain reachable in landscape or narrow windows; the canvas uses
  `layout_weight` to fill remaining space.
- **Accessibility**:
  - `CircuitView` and `CircDocumentView` are marked `importantForAccessibility="yes"`,
    `focusable="true"`, with localized `contentDescription` resources
    (`res/values/strings_accessibility.xml`). `CircDocumentView` also sets these in code,
    updates its description with component/wire counts, and overrides
    `onInitializeAccessibilityNodeInfo` to report its class name.
  - `CircDocumentActivity` hierarchy rows now use `setPaddingRelative`, so indentation follows
    layout direction in RTL.
- **Large fonts**: the shared button style (`Widget.LogisimMobile.Button` in `styles.xml`) now
  uses `wrap_content` height with `minHeight=38dp` and vertical padding instead of a fixed
  `38dp` height, so button labels can grow with the system font scale without clipping.
- **RTL in touched layouts**: physical `paddingLeft/Right` and `layout_marginLeft/Right` in
  `activity_main.xml` and `activity_circ_document.xml` were converted to `paddingStart/End` and
  `layout_marginStart/End`.

## HarmonyOS

- **Orientation / device types** (`module.json5`): `phone` and `tablet` were already enabled; the
  ability now declares `"orientation": "auto_rotation_restricted"` so rotation (subject to the
  system rotation lock) is allowed.
- **Window / status bar** (`EntryAbility.ets`): after `loadContent`, the main window explicitly
  disables fullscreen layout (`setWindowLayoutFullScreen(false)`) so the system reserves safe
  areas for status/navigation bars and cutouts on every page, and sets dark system bar colors
  with light content for contrast with the app theme.
- **Responsive breakpoints** (new `view/ResponsiveHelper.ets`, plus `Index.ets` and
  `CircDocumentPanel.ets`): a `mediaquery` listener on `(min-width: 840vp)` updates local
  `isWide` state and mirrors it to `AppStorage` (`wideLayout`), cleaned up in
  `aboutToDisappear`. On wide screens (tablets, landscape):
  - the main `Index` column and the main `CircDocumentPanel` column add horizontal padding;
  - `CircActionButton` tiles switch from 25% to 12.5% width, fitting twice as many action
    buttons per row.
  Phone layout is unchanged.
- **Accessibility**: `Canvas` in `Index` and `CircDocumentPanel` now exposes
  `accessibilityText` + `accessibilityLevel('yes')`; the main mode, palette, operation, file
  buttons, zoom controls and the shared `CircActionButton` also set `accessibilityText` and
  `accessibilityLevel('yes')`.
- **Large fonts**:
  - `Index` header navigation row is wrapped in a horizontal `Scroll` so it does not overflow on
    narrow screens or large font scales; main status text allows 3 lines; the label `TextInput`
    uses `constraintSize({ minHeight: 40 })` instead of a fixed height; op/file buttons
    ellipsize instead of clipping.
  - `CircDocumentPanel`'s edit property panel uses
    `constraintSize({ minHeight: 140, maxHeight: 260 })` instead of a fixed `160` height, and
    action button labels allow two lines with ellipsis.
- **RTL**: ArkUI's automatic mirroring for this app's layout is limited; the app is primarily
  Chinese/English and most controls mix explicit `left`/`right` padding and callback-driven
  actions, so RTL is not actively supported on HarmonyOS. This is a known limitation.

## Verification

- No Gradle or hvigor builds were run (per task constraint).
- Android: all modified/new XML files parsed successfully with Python
  `xml.etree.ElementTree`; all `@string`/`@color` references in the modified layouts resolve to
  existing resources; Java brace balance checked for the modified files; new string resources
  added in `strings_accessibility.xml`.
- HarmonyOS: `module.json5` parsed as valid JSON; brace/paren balance checked for all modified
  `.ets` files; changes use existing ArkTS/ArkUI APIs (`mediaquery`, `@StorageProp`,
  `accessibilityText`, `accessibilityLevel`, `window.Window` methods) with explicit types.
- Runtime/emulator verification was not performed.

## Limitations

- HarmonyOS RTL is not implemented (see above); Android RTL relies on `supportsRtl` and
  start/end padding in touched layouts, while some untouched secondary screens still use
  physical left/right attributes.
- Accessibility coverage is limited to key custom views/buttons/canvas; full TalkBack /
  screen-reader flows and custom canvas exploration were not implemented.
- HarmonyOS responsiveness is a bounded improvement (padding + denser action button grid);
  the `.circ` canvas and side panels are not reflowed into a multi-pane layout.
- `styles.xml` shared button style change affects all screens using the style; button height now
  grows with font scale rather than staying exactly 38dp.
- In `CircDocumentPanel`, fixed-height status/header areas outside the touched sections may
  still clip at very large font scales.
