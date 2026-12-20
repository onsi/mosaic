<p align="center">
  <a href="https://onsi.github.io/mosaic/"><img src="docs/icon.png" width="128" alt="Mosaic"></a>
</p>

<h1 align="center">Mosaic</h1>

<p align="center"><strong>Make window tiling fun again.</strong></p>

<p align="center"><a href="https://onsi.github.io/mosaic/"><strong>🌐 onsi.github.io/mosaic</strong></a></p>

Mosaic is a tiny menu bar app that moves and resizes windows with the keyboard.

## Install

```sh
brew tap onsi/tap
brew trust onsi/tap      # Homebrew loads casks from a third-party tap only once you trust it
brew install --cask onsi/tap/mosaic
```

The full name matters: Homebrew's own `mosaic` cask is a different app. Mosaic needs macOS 14 or later, and is signed and notarized. Or download `Mosaic-<version>.zip` from the [releases](https://github.com/onsi/mosaic/releases) and drag Mosaic to Applications.

## Shortcuts

Every shortcut is ⌃⌥⌘ plus a key (⌃⌥⌘⇧ for the steps). Pressing one again steps through its sizes.

| Keys | Action | Repeated presses |
|---|---|---|
| ⌃⌥⌘← | Move Left | ½ → ⅓ → ⅔ of the width, against the left edge |
| ⌃⌥⌘→ | Move Right | the same, against the right edge |
| ⌃⌥⌘↑ | Move Up | jumps to the top keeping its height; at the top: ½ → ⅓ → full → ⅔ of the height |
| ⌃⌥⌘↓ | Move Down | the same, from the bottom |
| ⌃⌥⌘⇧← ⌃⌥⌘⇧→ | Step Left, Step Right | one column along its grid, keeping its size; at the edge, into the display beside it (see below) |
| ⌃⌥⌘⇧↑ ⌃⌥⌘⇧↓ | Step Up, Step Down | one third of the height, for a window ⅓ or ⅔ tall; at the edge, into the display beside it |
| ⌃⌥⌘M | Maximize | fills the screen; again restores the window |
| ⌃⌥⌘C | Center | 80% → 60% → ⅓ of the screen both ways, centred |
| ⌃⌥⌘Space | Switch Display | the same spot on the next display |
| ⌃⌥⌘T | Tidy | on the front window's screen (up to 14 windows), moves windows apart until they don't overlap, as little as possible: shrinking them only if they can't all fit, never below half size, and lining up edges that end up nearly touching. Press again (before anything moves) to grow them until they fill the screen, and a third time to put everything back; if the tidy already covers the screen, the second press puts everything back |

On a display whose usable width is 2560 points or more (a 27″ 5K or larger, or an ultrawide), ⌃⌥⌘← and ⌃⌥⌘→ step through quarters too: ½ → ⅓ → ¼ → ¾ → ⅔. ⌃⌥⌘C sits on the same grid there: ¾ → ½ → ⅓.

To change a shortcut, or turn one off, choose **Customize Shortcuts…** from Mosaic's menu: click a shortcut and press the new keys, or click × to turn it off. **Reset to Defaults** brings them all back.

Adding ⇧ steps a window along its grid instead, to nestle windows side by side. ⌃⌥⌘⇧← and ⌃⌥⌘⇧→ move it one column, keeping its size: by a third for a window ⅓ or ⅔ wide, by a quarter for one ¼, ½ or ¾ wide. So three thirds go left, right, and then ⌃⌥⌘⇧← into the middle. ⌃⌥⌘⇧↑ and ⌃⌥⌘⇧↓ do the same by thirds of the height. Against a display's edge a step carries the window into the display beside it, at the near edge, keeping its size and its place along that edge (and snapping to that display's grid when its size along the step isn't on it: a ¼-wide window becomes ⅓ on a display without quarters, and a ½-wide one becomes ⅓ on a portrait display); it does nothing only when no display lies that way. A window off the grid (any size or spot you dragged it to) first snaps to the nearest grid width and column, keeping its rows, and the next press steps it; quarter widths are among the choices only on a display 2560 points or more wide, and vertically the choice is ⅓ or ⅔.

On a portrait display the two axes swap: ⌃⌥⌘↑ and ⌃⌥⌘↓ cycle full-width heights the way ←/→ cycle widths (with quarters when the display is 2560 points or more tall), ⌃⌥⌘← and ⌃⌥⌘→ behave as ↑/↓ do on a landscape one, and the steps swap with them.

## Permission

Mosaic moves other apps' windows through the Accessibility API, so it needs control of every app: on macOS 27.3 and later that's **System & App Protection Override**, with **Override System Protections** chosen; earlier versions call it **Accessibility**.

Until it has it, Mosaic shows a red dot on its menu-bar icon and an **Enable Permissions…** item at the top of its menu. That opens a short guide, with screenshots for your version of macOS, whose **Open System Settings** button takes you straight to the right pane.

The shortcuts themselves need no permission: Mosaic registers them with the system's hotkey API, which delivers only those key combinations.

## Building

Mosaic is a Swift package with no dependencies. You need Xcode 16 or later (Swift 6).

```sh
swift test                 # the layout logic's unit tests
scripts/build-app.sh       # tests, builds dist/Mosaic.app (universal), signs it and zips it
```

`build-app.sh` signs with the *Developer ID Application* identity of team `TEAM_ID` (default `8MJJTJUWLU`) and checks the signature against that team and Mosaic's bundle ID, or signs ad-hoc when the keychain has no such identity (`SIGN_IDENTITY=-` forces ad-hoc). Set `NOTARY_PROFILE` to a profile made with `xcrun notarytool store-credentials` to notarize and staple too.

## Releasing

```sh
NOTARY_PROFILE=mosaic scripts/release.sh
```

Bump the version first with `scripts/bump-version.sh patch|minor|major` (or an exact `N.N.N`), which commits `VERSION`; push `master`, then run the release. The board's manual **release** routine does all of this, picking the version from the commits since the last release. It builds and notarizes from a fresh clone of that commit, tags it `vVERSION`, publishes the zip as a GitHub release, and pushes the cask (`Packaging/homebrew/mosaic.rb`, filled in) to [onsi/homebrew-tap](https://github.com/onsi/homebrew-tap), from which the commands under *Install* install it.

Mosaic turns on *Launch at Login* the first time it runs; its menu turns it off again.

## Layout

- `Sources/MosaicCore` — the geometry of every action, and tidy and fill (`Tidy.swift`, `Fill.swift`: annealing searches), as pure functions. Fully unit-tested in `Tests/MosaicCoreTests`.
- `Sources/Mosaic` — the app: menu bar item, hotkeys (`HotKeys.swift`), Accessibility (`AXWindow.swift`, `Permission.swift`) and the glue (`WindowManager.swift`).
- `Packaging` — `Info.plist`, the icons the build script puts in the app bundle, and the Homebrew cask.
