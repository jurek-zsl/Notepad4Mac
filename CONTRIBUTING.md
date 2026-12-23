# Contributing

Thanks for looking. Notepad4Mac stays small on purpose, so the bar for new features is "does a plain Notepad do this?".
Bug fixes, polish, new skins and tests are always welcome.

## Set up

You need macOS 14 or later and a Swift 6 toolchain.

```bash
swift test                # the whole suite
Scripts/build-app.sh      # build/Notepad4Mac.app (universal; ARCHS=native for this Mac only)
DEVKIT=1 Scripts/build-app.sh   # build/Notepad4Mac DevKit.app, the app for making skins
Scripts/release.sh        # signed, notarized .dmg; maintainers only, needs a Developer ID certificate
Scripts/update-cask.sh    # after publishing a release: point Casks/notepad4mac.rb at it, then commit
Scripts/pack-skin.sh DIR  # pack a skin folder into an .npsz (see docs/making-skins.md)
```

## Guidelines

- **Tests first for logic.** Anything that does not need a window belongs in `Sources/NotepadCore` with a test in
  `Tests/NotepadCoreTests`. The app target only draws and wires things up.
- **The DevKit stays out of the app.** Both apps are built from the same sources. What only Notepad4Mac DevKit needs goes into `Sources/DevKitCore`
  (logic, with tests in `Tests/DevKitCoreTests`) or `Sources/Notepad4Mac/DevKit` (windows), or behind `#if DEVKIT` where it must sit in another
  file. `Scripts/check-separation.sh build/Notepad4Mac.app "build/Notepad4Mac DevKit.app"` checks this, also in CI. The DevKit asks the app's own code
  for every colour, size and limit, so change a rule in `NotepadCore` and both follow.
- **No dependencies.** Apple frameworks only.
- **Keep it crisp.** Custom drawing uses whole-point rectangles and `Crisp` helpers, no anti-aliasing, no shadows,
  no rounded corners.
- **Skins are untrusted input.** Anything that reads a skin file must stay in memory, respect the limits in
  `ZipArchive`, and never use a name from the zip as a path.
- **Never commit third-party skins or artwork.** Winamp skins belong to their authors. The bundled skins and the icon
  are generated from `Scripts/make-skins.swift` and `Scripts/make-icon.swift`; change those scripts and rerun them
  rather than editing the outputs by hand.

## Sharing a plugin or a skin

Community plugins and skins live in [notepad4mac-customization](https://github.com/jurek-zsl/notepad4mac-customization), not here: open your pull request there
(it has its own checks and contribution guide). This repository keeps only the app and the example plugins the tests use.

## Making a skin

See [docs/making-skins.md](docs/making-skins.md). If you would like to see your skin bundled, open an issue with the
`.npsz` attached and say that you are happy for it to ship under the MIT license.

## Pull requests

Keep them focused, run `swift test` first, and describe what changed and why. For visible changes, a before and after
screenshot helps (see the `NOTEPAD_SNAPSHOT` hook in `Sources/Notepad4Mac/DebugHooks.swift`).
