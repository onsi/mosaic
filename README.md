# Mosaic

Mosaic is a tiny menu bar app that moves and resizes windows with the keyboard. It's based on [Rectangle](https://github.com/rxhanson/Rectangle), which is based on [Spectacle](https://github.com/eczarny/spectacle).

## Install

```sh
brew tap onsi/tap
brew trust onsi/tap      # Homebrew loads casks from a third-party tap only once you trust it
brew install --cask onsi/tap/mosaic
```

The full name matters: Homebrew's own `mosaic` cask is a different app. Mosaic needs macOS 14 or later, and is signed and notarized. Or download `Mosaic-<version>.zip` from the [releases](https://github.com/onsi/mosaic/releases) and drag Mosaic to Applications.

## Shortcuts

Every shortcut is ⌃⌥⌘ plus a key. Pressing one again steps through its sizes.

| Keys | Action | Repeated presses |
|---|---|---|
| ⌃⌥⌘← | Move Left | ½ → ⅓ → ⅔ of the width, against the left edge; a window on the grid but away from that edge steps one column left instead (see below) |
| ⌃⌥⌘→ | Move Right | the same, against the right edge |
| ⌃⌥⌘↑ | Move Up | at the top: ½ → ⅓ → full → ⅔ of the height; a third-height window climbs a third at a time |
| ⌃⌥⌘↓ | Move Down | the same, from the bottom |
| ⌃⌥⌘M | Maximize | fills the screen; again restores the window |
| ⌃⌥⌘C | Center | 80% → 60% → ⅓ of the screen both ways, centred |
| ⌃⌥⌘Space | Switch Display | the same spot on the next display |
| ⌃⌥⌘T | Tidy Into Grid | tiles the visible windows on the front window's screen into a grid, each taking the cell nearest where it was (up to 14 windows); again, before anything moves, undoes it |

On a display whose usable width is 2560 points or more (a 27″ 5K or larger, or an ultrawide), ⌃⌥⌘← and ⌃⌥⌘→ step through quarters too: ½ → ⅓ → ¼ → ¾ → ⅔. ⌃⌥⌘C sits on the same grid there: ¾ → ½ → ⅓.

⌃⌥⌘← and ⌃⌥⌘→ also nestle windows side by side. A window on a column grid that isn't yet against that side's edge steps one column toward it, keeping its size: by a third for a window ⅓ or ⅔ wide, by a quarter for one ¼, ½ or ¾ wide. So three thirds go left, right, and then one press into the middle. Against the edge, or off the grid, the key snaps to the edge and cycles widths as above.

## Permission

Mosaic moves other apps' windows through the Accessibility API, so it needs the permission macOS 27 calls **System & App Protection Override** (earlier versions called it **Accessibility**).

On macOS 27.3 and later that permission can be given app by app, and that narrow form is all Mosaic asks for: allowed for TextEdit alone, it can move TextEdit's windows while every other app refuses it. When you use a shortcut on an app Mosaic may not control yet, Mosaic says so in a dialog whose **Open System Settings** button takes you to Privacy & Security → System & App Protection Override, where you allow that app for Mosaic. (Mosaic shows its own dialog because macOS shows none when a menu-bar app asks.) If you'd rather approve every app at once, choose **Allow Control of All Apps…** from Mosaic's menu. On older macOS the permission is all-or-nothing, and is called **Accessibility**.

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

- `Sources/MosaicCore` — the geometry of every action and the tidy grid, as pure functions in normalized screen coordinates. Fully unit-tested in `Tests/MosaicCoreTests`.
- `Sources/Mosaic` — the app: menu bar item, hotkeys (`HotKeys.swift`), Accessibility (`AXWindow.swift`, `Permission.swift`) and the glue (`WindowManager.swift`).
- `Packaging` — `Info.plist`, the icons the build script puts in the app bundle, and the Homebrew cask.
