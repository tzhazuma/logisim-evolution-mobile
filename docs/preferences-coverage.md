# Preference Coverage (Theme & Language)

This document tracks how the theme (light/dark, including system) and language (zh/en, including system) preferences are applied across secondary workbench and analysis screens on Android and HarmonyOS. Primary document screens (`MainActivity`, `CircDocumentActivity`, `Index.ets`, `CircDocumentPanel`, `CircuitCanvas`/`CircuitView`) are owned separately and are not listed here.

## Shared helpers

### Android — `PreferenceApplier.java`
- `resolvePalette(context, store)` returns the dark/light `Palette` (`background`, `panel`, `border`, `textPrimary`, `textSecondary`, `canvas`).
- `applyActivityTheme(activity, palette)` / `tintTree(view, palette)` walk the content view tree on `onResume` and remap only stock dark/light theme literal colors (`ColorDrawable` backgrounds and text/hint colors) to the active palette. Semantic colors (error red, warning amber, accent cyan, success green, signal colors) are preserved.
- `apply(activity, store)` resolves the palette and themes the activity tree; returns the palette for use by dynamic row/cell builders and status setters.
- `localize(activity, viewId, store, zhRes, english)` switches a button/label between its Chinese string resource and an English string based on the effective language.
- `pick(store, zh, en)` / `isEnglish(store)` for inline strings.

### HarmonyOS — `PreferenceApplier.ets`
- `paletteFor(light)` returns the shared `PreferencePalette` (`bg`, `panel`, `card`, `border`, `text`, `muted`, accents, canvas).
- `resolveLightMode(store, context)` and `isEnglishLanguage(store)` resolve the effective theme/language.
- `pickLocalized(english, zh, en)` selects localized text.
- Each secondary panel holds `@State lightMode` / `@State english`, calls `refreshPreferences()` in `aboutToAppear()` (or on mount), exposes `palette()` backed by `paletteFor(this.lightMode)`, and replaces hard-coded panel/card/border/text colors with palette lookups so theme changes apply on next mount/refresh.

## Android coverage

| Screen / Activity | Theme application | Language application |
| --- | --- | --- |
| `SocWorkbenchActivity` | `PreferenceApplier.apply` tree theming on `onResume`; status text color follows `palette.textPrimary`. | Key buttons: Assemble, Disassemble, Run, Step, Reset. |
| `VhdlEditorActivity` | Tree theming; dynamic input/button builders use `palette.panel` / `primaryText()`; `primaryText()` used for status/result colors. | Key buttons: Parse/Validate, Normalize VHDL, Template, Simulate, Export/Save, Back. |
| `VerilogWorkbenchActivity` | Tree theming; status/result colors use `primaryText()`. | Key buttons: Parse/Validate, Normalize output, Simulate, Clear, Export Verilog, Back. |
| `TclConsoleActivity` | Tree theming; status default text color follows palette. | Run, Insert sample, Clear editor, Clear output, Save script, Save output. |
| `ExternalToolsActivity` | Tree theming; status lines use palette secondary text for empty state; header status follows palette. | Save paths, Refresh status, Back; header title prefix localized; workbench title. |
| `TruthTableActivity` | Tree theming; table header row uses `palette.panel`; generated cells use palette primary text. | Switch circuit, Back, K-map, Import, Export, Build circuit. |
| `TestVectorActivity` | Tree theming; header row uses `palette.panel`; cell/status text uses palette primary text. | Choose vector file, Run, Stop, Reset, Back. |
| `HexEditorActivity` | Tree theming; dynamic hex rows use `palette.panel`; value text uses palette primary. | Jump, Open image, Save image, Write, Prev, Next, Clear, Back. |
| `PlaEditorActivity` | Tree theming; dynamic checkboxes/comments/cells/buttons use palette text colors. | Apply size, Add term, Copy text, Copy LaTeX, Back, Parse and apply text. |
| `FpgaCommanderActivity` | Tree theming; status/board/pin/IO/component text uses palette (`primaryText()` / `textSecondary`); dynamically created buttons and inputs follow palette. | Choose board, Edit board, Extract ports, Auto assign, Run DRC, Flow report, Export text/CSV/VHDL/Verilog, Clear, Back. |
| `FpgaBoardEditorActivity` | Tree theming; status/summary/button/input text follows palette; dynamic empty-state text uses palette secondary. | Validate, Save, Reset, Add pin, Bulk add pins, Add component, Back. |
| `PreferencesActivity` | `onResume` reloads store and re-applies language + theme; tree theming applies palette to root and labels; hints use palette secondary text. | Full zh/en label and hint switching, including updated cross-screen coverage hints. |

Android localization is intentionally minimal for secondary screens: key titles/action buttons switch to English, while most layout labels, generated status messages, toasts, and dialog titles remain Chinese resource strings.

## HarmonyOS coverage

| Panel / View | Theme application | Language application |
| --- | --- | --- |
| `SocWorkbenchPanel` | Palette replaces panel/card/border/text/muted colors; `refreshPreferences()` on mount. | Title, Back, byte mode, section labels. |
| `VhdlEditorPanel` | Palette replaces panel/card/dark/border/text/muted; refresh in `aboutToAppear`. | Title, Back, entity/ports/stimulus labels, structured editor headings. |
| `VerilogWorkbenchPanel` | Palette replaces panel/card/dark/border/text/muted; refresh in `aboutToAppear`. | Title, Back, stimulus label. |
| `TclConsolePanel` | Palette replaces panel/card/dark/border/text/muted; refresh on mount. | Title, Back, script/output headings. |
| `ExternalToolsPanel` | Palette replaces panel/card/dark/border/text/muted; refresh in `aboutToAppear`. | Title, Back, Save paths, Refresh status, hint/section labels. |
| `FpgaCommanderPanel` | Palette replaces panel/card/dark/border/text/muted; refresh in `aboutToAppear`. | Back, Edit, Clear, Save, Cancel, Flow report, DRC results, HDL analysis, report actions. |
| `FpgaBoardEditorPanel` | Palette replaces panel/card/dark/border/text/muted; refresh in `aboutToAppear`. | Back, title, field labels, Apply/Cancel, XML preview, diagnostics, Add IO component. |
| `TruthTablePanel` | Palette replaces background/panel/border constants; refresh in `aboutToAppear`. | Back, Switch circuit, Regenerate, Import/Export actions, generated circuit/view labels, expression headings. |
| `TestVectorPanel` | Palette replaces background/panel/border; refresh on mount. | Back, load text button, empty-data message. |
| `HexEditorPanel` | Palette replaces panel/row/border/text/muted; refresh in `aboutToAppear`. | Title, Address, Value labels. |
| `PlaEditorPanel` | Palette replaces panel/card/border/text/muted; refresh in `aboutToAppear`. | Title, Back, Delete, Inputs, Outputs, Actions. |
| `PreferencesPanel` | Already theme-aware via `lightMode` + store; English/Chinese hints updated to reflect new coverage. | Already fully localized; refreshed on `aboutToAppear`. |
| `CircWorkflowPanels` (`FavoritesCatalogPanel`, `CircLibraryManagerPanel`) | Palette replaces panel/dark/border/text/muted in both panels; refresh on mount/each `aboutToAppear`. | Favorite hint, Place, Project Library Manager, Close, Add library, Set as main, empty-state text. |
| `SimulationOptionsPanel` | Palette replaces panel/dark/text/muted; refresh in `aboutToAppear`. | Title, Back, Restore defaults, Cancel, Apply, policy label. |
| `CircDirectoryExport` | No UI/theme surface (pure export helper); skipped. | No UI strings; skipped. |

## Remaining gaps

- **Android dialogs**: `AlertDialog` and picker/dialog internals (e.g. FPGA board chooser, PLA/Hex confirmation dialogs) still use platform/theme defaults or Chinese-only titles/messages; only activity content trees are themed.
- **Android dynamic rows**: Some programmatically created secondary rows/cells still use resource colors (`getColor(R.color.*)`) outside the palette remap, especially when created after `onResume`; these may not fully repaint until the next resume.
- **Android language**: Status messages, toasts, dialog buttons, layout static labels, and generated listing/error text remain Chinese; only key action buttons/titles are localized.
- **HarmonyOS inner chip components**: Small inner components in `FpgaCommanderPanel.ets` (`FpgaActionChip`) and `FpgaBoardEditorPanel.ets` (`EditorChip`) still use fixed dark literals for their chip backgrounds/text; they are nested components without preference state.
- **HarmonyOS language**: Most status messages, validation diagnostics, dialog/overlay text, and generated report content remain Chinese; only key titles/buttons/labels are localized.
- **Custom canvases / editors**: `KarnaughMapPanel`, `VhdlEntityDiagramView` (Android), and custom canvas/table internals follow their own color constants; theme remapping covers surrounding containers and standard text views but not canvas-drawn pixels.
- **Chronogram screens**: `ChronogramActivity`, `ChronogramPanel` and related Chronogram files are owned by another change and were intentionally excluded.
- **Primary screens**: `MainActivity`, `CircDocumentActivity`, `CircuitView`, `Index.ets`, `CircDocumentPanel`, `CircuitCanvas` are owned by other changes and were not modified for theme/language coverage here. (Preference categories below do apply canvas/grid/auto-save/experimental settings to these screens.)

## Preference categories and application points

Backing stores: Android `PreferencesStore.java` (SharedPreferences `logisim_mobile_preferences`) and HarmonyOS `PreferencesStore.ets` (same store name). All existing keys are unchanged; new keys are additive and every getter falls back to its default.

| Category | Keys | Defaults | Application points |
| --- | --- | --- | --- |
| Language / Theme | `pref_language`, `pref_theme` | `system`, `dark` | Existing theme/language coverage above and in primary screens. |
| Simulation | `pref_sim_speed`, `pref_show_pin_values`, `pref_show_wire_values` | `1x` (index 1), `true`, `true` | Existing simulation speed/display consumers in `CircDocumentActivity`, `MainActivity`, `CircDocumentPanel`, `Index.ets`. |
| External tool paths | `pref_vhdl_sim_path`, `pref_yosys_path`, `pref_fpga_tools_path` | empty strings | Shown in `PreferencesActivity` / `PreferencesPanel` with validation/hint notes; stored as strings and read by `ExternalToolsActivity` / `ExternalToolsPanel`. |
| Experimental features | `pref_experimental_features` | `false` | Gates the visible External Tools workbench entry: Android `MainActivity` hides `btn_external_tools` (`PreferenceApplier.showExperimentalEntries`); HarmonyOS `Index.ets` hides the `外部工具/Tools` chip (`experimentalEntriesEnabled` / `experimentalEnabled`). |
| Canvas & editor defaults | `pref_show_grid`, `pref_snap_to_grid`, `pref_grid_size` | `true`, `true`, index 0 = `10 px` (index 1 = `20 px`) | Android: `CircDocumentView.setCanvasPreferences` draws the grid and applies grid size/snap in drag snapping; `CircDocumentActivity.snapGrid` honors snap/grid size for taps/placement; legacy `CircuitView` honors show-grid (fixed 40-unit grid, no snap). HarmonyOS: `CircDocumentPanel` draws the grid and uses `gridSize` for drag/wire/placement snapping through `snapNumber`/`snapPoint`; legacy `CircuitCanvas` honors show-grid (fixed 40-unit grid, no snap). |
| Auto-save interval | `pref_autosave_interval` | index 0 = default (legacy debounce: 1200 ms Android `.circ`, 800 ms Harmony) | Android `CircDocumentActivity` passes `getAutoSaveDelayMs(AUTO_SAVE_DEBOUNCE_MS)` to `AutoSaveController`; HarmonyOS `CircDocumentPanel` and `Index.ets` pass `getAutoSaveDelayMs(AUTO_SAVE_DELAY_MS)` to `AutoSaveSession`. Options: default, 15s, 30s, 60s, off (off uses a 24h delay so idle auto-save is effectively disabled while pause/hide/manual saves still flush). |
| Reset / About | none stored | n/a | Android `PreferencesActivity` reset button calls `PreferencesStore.resetToDefaults()` (`SharedPreferences.clear`) and reloads UI; HarmonyOS `PreferencesPanel` reset calls `resetToDefaults()` (`clearSync`) and reloads. About cards show app version (`appVersionName()` on Android, `0.1.0` on HarmonyOS).

Notes: The "default" auto-save option preserves the historical debounce values; non-default intervals take effect when the document screen/panel creates its auto-save session (next open), not mid-session. Grid size affects `.circ` editing/snapping and grid rendering; legacy canvases keep their 40-unit visual grid. `PreferenceApplier` exposes `resolveGridSize` / `showExperimentalEntries` (Android) and `resolveGridSize` / `experimentalEntriesEnabled` (HarmonyOS).
