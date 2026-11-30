# The patches

`patches/api-<level>/<project>/NNNN-*.patch` are `git format-patch` files: one set per Android API
level (`api-36` for Android 16, `api-37` for Android 17), one folder per git project in the
source tree. `tools/apply-patches.sh` applies them with `git am`; [INSTALL.md](INSTALL.md#2-apply-the-patches)
shows how.

The `api-36` set was made against LineageOS `lineage-23.2` and applies cleanly to its current tips of
`android_frameworks_base` and `android_packages_apps_Launcher3`. The `api-37` set is the same series
ported to LineageOS `lineage-24.0`, and applies to its tips the same way. What changed for Android 17:

- The AIDL calls got new ids, because Android 17 took the old ones: `ISystemUiProxy`
  `toggleNotificationPanelOnDisplay` / `toggleQuickSettingsPanelOnDisplay` are 64 / 65, and
  `ILauncherProxy.onStatusBarIconsChanged` is 41.
- SystemUI 0001 asks `ShadeExpansionTargetDisplayInteractor` which display a tray tap targets, and
  sets the bottom-anchor swipe actions on Android 17's panel action view models.
- SystemUI 0002 reads Android 17's `TileUiState` (`visualState`, `handlesToggleClick`).
- Launcher3 0001 keeps Android 17's More options button next to the system bar's extra buttons, and
  0003 implements the `ILauncherProxy` callback in `sysuiconnection/TISBinder.kt`.

**Apply both series together.** The two projects talk over AIDL interfaces that SystemUI owns:
Launcher3 0001 calls methods SystemUI 0001 adds to `ISystemUiProxy`, and Launcher3 0003 implements
the callback SystemUI 0003 adds to `ILauncherProxy`. Launcher3 builds against SystemUI's shared
library, so it won't compile without the SystemUI series.

## frameworks/base (SystemUI)

| # | Patch | What it does |
|---|---|---|
| 0001 | Open Dual Shade panels above a bottom tray | Adds `ShadePanelAnchor` (`anchor=bottom_end`): the floating panels open from the bottom right above a tray, and swiping down closes them. Adds `ISystemUiProxy` calls so the taskbar tray can open each panel on its own display. |
| 0002 | Add a KitKat skin for the Dual Shade panels | With `style=kitkat`: Quick Settings becomes a KitKat-style list of rows with Holo switches under a big blue clock, and the panels get Holo colors (`RetroUiStyle`, `KitKatTileList`). |
| 0003 | Send status bar icons to the launcher tray | Forwards the status bar's icons (Bluetooth, alarm, Do Not Disturb, ...) to the launcher over `ILauncherProxy`, so the tray can show them when the top status bar is hidden. |
| 0004 | Read the applied retro style from Settings.Secure | Switches `RetroUiStyle` and `ShadePanelAnchor` from system properties to the `retro_ui_applied` secure setting RetroStyle writes ([why](HOW_IT_WORKS.md#why-a-secure-setting-and-not-system-properties)). |
| 0005 | Use the theme pack's shade panel and accent colors | Reads `panel_color` (the shade panels' background, both skins) and `accent` (the KitKat skin's clock and switches) from `retro_ui_applied`, so theme packs can color the shell ([THEME_SPEC.md](THEME_SPEC.md#shell)). |
| 0006 | Localized panel blur and Glass dialog/window chrome | `panel_blur` / radii drive Dual Shade `BackgroundBlurDrawable` and skip fullscreen overlay blur; SystemUI dialogs and focused freeform tasks honor `dialog_*` / `window_*` ([BLUR_AND_TRANSPARENCY.md](BLUR_AND_TRANSPARENCY.md)). |
| 0007 | Use fillMaxSize for Dual Shade panel local blur | Replaces `matchParentSize` (unavailable here) so SystemUI-core kotlinc succeeds. |
| 0008 | Tint Dual Shade panel blur and re-read freeform window style | `BackgroundBlurDrawable.setColor` keeps `panel_color` over blur; freeform `window_*` re-reads `retro_ui_applied` each apply. |
| 0009 | Size Dual Shade panel blur to content height | Use `BoxScope.matchParentSize` for the blur layer so Glass panels wrap content instead of filling the shade container. |

The Dual Shade fixes (stuck heads-up notifications, the shade swallowing taps, the lockscreen
crash, the Quick Settings volume slider) live in [dual-shade](https://github.com/Bliss-Bass/dual-shade), which
retro-style requires. Its `frameworks/base` series is independent of this one: either can be
applied first. On Android 17 Dual Shade is upstream and dual-shade has no `frameworks/base` series.

## packages/apps/Launcher3 (the taskbar)

| # | Patch | What it does |
|---|---|---|
| 0001 | Add the tablet system bar layout | `RetroSystemBar` and `SystemBarNavLayoutter`: back/home/recents and optional extra buttons (volume, screenshot, sleep) at the start, and `TaskbarSystemTrayView` at the end with notifications, network, battery, volume and the clock. KitKat look with `style=kitkat`. |
| 0002 | Keep the colors of the KitKat tray status icons | The KitKat tray icons are full-color Holo images; don't tint them. |
| 0003 | Show SystemUI's status bar icons in the system bar tray | Receives the icons SystemUI 0003 sends and draws them in the tray. |
| 0004 | Keep a notifications bell in the system bar tray | The notifications target used to vanish with no notifications; now a bell keeps it reachable, and KitKat gets a divider between notifications and status. |
| 0005 | Keep system bar apps clear of the buttons and the tray | Desktop mode start-aligned the app icons over the left buttons. Lays them out between the buttons and the tray: at the start, centered (default) or at the end. |
| 0006 | Keep the system bar tray touchable without app icons | With no app icons showing, the taskbar only took touches over the nav buttons, so taps on the tray fell through. |
| 0007 | Keep the whole system bar in front of the shade | Opening a panel faded the app icons behind the shade's blur while the buttons stayed on top; on the system bar the whole bar stays in front. |
| 0008 | Read the applied retro style from Settings.Secure | Switches `RetroSystemBar` from system properties to `retro_ui_applied`. |
| 0009 | Let the system bar pick its home screen background | `RetroBarBackground`: with `bar_background` set, the system bar draws its own background on home (solid, a 4.x shadow gradient, semi-transparent or transparent) instead of whatever the stock taskbar draws there. Fullscreen apps keep the stock background; desktop freeform is covered by 0022. |
| 0010 | Keep the volume icon in the KitKat tray without volume buttons | The tray shows a volume icon whenever the bar has no volume buttons next to the nav buttons; KitKat used to leave it out and had no volume control on the bar by default. |
| 0017 | Scale All Apps overlay blur from retro panel_blur_radius | When `panel_blur=1`, the taskbar All Apps / start overlay max blur follows `panel_blur_radius` from `retro_ui_applied`. |
| 0018 | Honor panel_blur and panel_color on All Apps background | Opt All Apps into blur when `panel_blur=1` and draw `panel_color` (with alpha) instead of the opaque stock over-blur fill. |
| 0022 | Keep UI Style bar background under freeform desktop | Draws `RetroBarBackground` in desktop freeform (not only when `!isInApp`); keeps a stock system-bar fill when SmartDock scrim is disabled; does not zero bar alpha while home is only behind freeform. |

## Maintaining the series

The rule: **patches are always generated from commits, never edited by hand.** A hand-edited
patch can look right and still apply wrongly (bad hunk counts, stale blob ids). Keep the real
commits on a branch in each project and regenerate the files from them.

### Updating a patch

Say SystemUI 0002 needs a change:

```sh
cd frameworks/base
git log --oneline -9                      # find "SystemUI: Add a KitKat skin ..."
# make the change, then fold it into that commit:
git commit --fixup=<sha of 0002>
GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash <sha of 0001>
```

Then regenerate the whole series into this repo (it renumbers from 0001):

```sh
base=$(git merge-base HEAD m/lineage-24.0)   # or the upstream commit the series sits on
rm ../../vendor/retro-style/patches/api-37/frameworks/base/*.patch
git format-patch -o ../../vendor/retro-style/patches/api-37/frameworks/base "$base"..HEAD
```

### Adding a patch

Commit it on top of the series in the project, then regenerate as above. Write the commit message
for someone who has never seen the code: what was wrong or missing, and what the change does.

New files a patch adds start with retro-style's header (copyright Navotpala Tech, SPDX
`AGPL-3.0-only OR LicenseRef-Navotpala-Commercial`; copy it from `RetroUiApplied.kt`). Files the
patch only changes keep their AOSP Apache header. See [LICENSING.md](../LICENSING.md).

### Moving to a newer LineageOS

```sh
repo sync frameworks/base packages/apps/Launcher3
vendor/retro-style/tools/apply-patches.sh check
```

If `check` passes, apply and regenerate. If a patch conflicts on a Lineage tip, apply the series by
hand with `git am --3way`, resolve each conflict, then regenerate every patch from the resulting
commits into `patches/api-<level>/`.

### ROM-specific resolutions (Bliss OS and others)

Some ROMs diverge from the Lineage tip the canonical series targets. Keep the shared
`patches/api-<level>/` series intact and drop only the failing patches under:

```
patches/api-<level>-resolutions/<rom>/<project>/NNNN-*.patch
```

Use the **same basename** as the canonical patch. Each resolution file must still be real
`git format-patch` output (same subject as the canonical patch so `status` keeps working).

`tools/apply-patches.sh` tries the canonical patch first; on `git am` failure it walks every
matching file under `api-<level>-resolutions/*/` until one applies. Prefer a ROM with
`ROM=blissos` (or another folder name). Example for Bliss OS on Android 17:

```sh
API=37 ROM=blissos vendor/retro-style/tools/apply-patches.sh apply
```

After resolving a conflict on Bliss: commit in the project, `git format-patch -1 <sha>`, copy the
file into `patches/api-37-resolutions/blissos/<project>/` with the canonical basename, and leave
the canonical `patches/api-37/` file unchanged.

### Verifying

- `apply-patches.sh check` applies the series in a throwaway worktree.
- In the project, `git apply --check --reverse <patch>` passes when that patch is already in the
  tree.
- Build SystemUI and Launcher3 (`m SystemUI Launcher3QuickStep`) and run the matrix test
  ([TESTING.md](TESTING.md)).
