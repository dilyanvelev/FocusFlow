# FocusFlow

Floating Pomodoro widget for macOS 15+ (Apple Silicon only). Swift, SwiftUI + AppKit, AVFoundation, built with SwiftPM. Fully offline, no third-party dependencies. The UI is in Bulgarian and English; README, changelog and release notes are in Bulgarian; code, identifiers, comments and commit messages are in English. Dates are written DD-MM-YYYY.

## Start of a session

1. `git status -sb && git branch -vv`: finished work may sit on an unpushed branch.
2. Top entry of `CHANGELOG.md`: what the latest version contains. `README.md` is the full description of the behavior.
3. "Open work" at the end of this file.

## Commands

| Task | Command |
|---|---|
| Unit tests | `./Scripts/test.sh` |
| Build `dist/FocusFlow.app` (release, ad-hoc signed) | `./Scripts/build.sh` |
| Build the app and `dist/FocusFlow.dmg` | `./Scripts/package.sh` (`--no-build` reuses the app) |
| End-to-end self-test of the built app | `./Scripts/selftest.sh` (build first; needs `ffmpeg`) |
| Check localization keys | `python3 Scripts/check_strings.py` (also part of the build) |

Only the Command Line Tools are installed: no Xcode, no XCTest. Tests use Swift Testing and need the flags in `test.sh`, so do not run plain `swift test`.

A code change is done when unit tests, build and self-test pass. Read the results before committing. Self-test screenshots are in `$TMPDIR/focusflow-selftest/shots`; after a visible UI change, look at them and refresh the matching files in `docs/screenshots/`.

## Careful: real user data and side effects

- The app is installed and in daily use on this Mac. Its data is `~/Library/Preferences/com.focusflow.app.plist` and `~/Library/Application Support/FocusFlow/`. Never delete or edit it.
- **Never run the binary with `--uninstall`, or `Scripts/uninstall.sh`**: both remove the app and its real data without asking. Running the built app normally also uses the real settings; `--selftest <dir>` is isolated.
- `selftest.sh` quits a running FocusFlow (this ends the current session; its time is recorded) and does not start it again: if it is running, ask first. It opens windows, plays sounds and sends real ⌥⌘ key presses to the system, so nobody should type during the run. The check that the system volume is unchanged fails if someone changes the volume during the run; run it again.
- `package.sh` detaches `/Volumes/FocusFlow` and styles the DMG window through Finder. `styled: no` at the end means Automation permission is missing and the layout is plain.
- Test runs may leave `FocusFlowTests-*.plist` and `FocusFlowSelfTest.plist` in `~/Library/Preferences`. Those can be removed.

## Architecture

- `src/Core/` (`FocusFlowCore`): logic without UI. The unit tests cover only this target.
  - `TimerEngine`: value type, a state machine. Time is passed in as `now` and it works with an absolute end date; it never counts ticks.
  - `Settings`: all setting models, presets, hotkey bindings, tasks. `StatsStore`: per-day aggregates in JSON, CSV export.
  - `AudioSynth`, `DSP`: built-in sounds generated in code. A recording `Resources/Sounds/<id>.m4a` (mono, 44.1 kHz) replaces the generated one (`AudioService.recording`). `Models`: `SoundCatalog` with the sound ids.
- `src/App/`: the app.
  - `AppController` creates and connects everything. `SettingsStore` is the single source of truth and saves automatically.
  - `TimerViewModel` drives the engine, wakes only when the displayed second changes, and syncs audio, warning and fade.
  - `WindowService` owns the floating `NSPanel` (size, position, snapping, blur or Liquid Glass). `AudioService` is one `AVAudioEngine`: voice → bus per category → main mixer.
  - `WidgetViews` holds the three widget sizes. `SelfTest` holds the end-to-end checks.

## Recipes

- **New setting:** property with a default in the right struct in `Settings.swift`, its key in `K`, a tolerant line in `init(from:)` (clamp numbers), a control in `SettingsViews.swift`, strings, and a test that old JSON without the key still loads.
- **New visible text:** `L("key")` plus the key in both `Resources/bg.lproj` and `Resources/en.lproj` (`Localizable.strings`); `check_strings.py` fails if they differ. Keys built at runtime must also be added to the list in `check_strings.py`.
- **New built-in sound:** id in `SoundCatalog`, a case in `AudioSynth.render`, the string `sound.<id>`, and the id in `check_strings.py`.
- **New recording:** the M4A file in `Resources/Sounds/`, a check in `SelfTest.swift` that it loads (a bad file silently falls back to the generated sound), and the credit in `docs/SOUNDS.md`, README → Лиценз and `about.credits`.
- **New behavior:** a unit test for Core logic, a check in `SelfTest.swift` for window, audio or wiring.

## Gotchas

- `@Published` fires in `willSet`: inside a sink use the emitted value, not the property, and never change settings there directly (defer with `DispatchQueue.main.async`).
- The widget panel is non-activating and never key, so a text field in it gets no input. Ask in a dialog, as `AppController.askForTask()` does.
- `NSGlassEffectView` needs macOS 26: guard with `LiquidGlass.isAvailable`. Self-test screenshots show neither glass nor blur. The glass view turns off `translatesAutoresizingMaskIntoConstraints` on its content; restore it when moving the content back.
- Finder draws DMG icon labels in black even in dark mode, so the DMG background stays light (`Scripts/make_dmg_background.swift`).
- Core Audio announces changes of `kAudioProcessPropertyIsRunning` only; `IsRunningOutput` has the right value but sends no notification.

## Product decisions (do not undo without asking)

- Mini widget: fixed 145 × 44 pt, no expansion on hover, no progress line, expand button always visible.
- The task menu in the widget only selects tasks; removing them is in Settings → Таймер.
- An interrupted focus session records its time but counts as completed only if the option is on and the threshold is reached. Time while the Mac sleeps is not counted.
- Changing the widget size grows it from the nearest screen corner; going back to the size it was placed at restores the exact position.
- Smart pause: a locked screen or sleep pauses focus sessions only; back within a minute it resumes silently, after that a dialog asks whether the time counts. The lock state comes from `com.apple.screenIsLocked` / `screenIsUnlocked`, which Apple does not document.
- At most two background sounds play at once (`ambient`, `ambient2`), each with its own channel.
- Looping sounds fade out over the last 5 seconds of a session.
- The brown noise was tuned by ear to a reference and approved; leave `deepBrown` as it is.
- The DMG has no text file, only the app and the Applications shortcut.
- Liquid Glass is optional and off by default.
- Play/Pause key (off by default): a clip playing in the active app has priority, then a session in progress, then anything that plays. `MediaKeyRouter` holds the rule.
- A first start follows the system language (`AppSettings.initialLanguage`); saved settings keep theirs. The self-test runs in Bulgarian and switches to English for its own checks and `shots/en`.

## Git and releases

- One branch per task, small Conventional Commits. Pushing and publishing happen only when explicitly requested; `git push origin <branch>:main` updates the public `main`.
- Every shipped change is a versioned GitHub Release:
  1. Version (SemVer; a new feature raises the minor version) and build number in `Resources/Info.plist`.
  2. `CHANGELOG.md`, the affected parts of `README.md` (including test counts) and the `welcome.whatsnew` string (both languages).
  3. `test.sh`, `package.sh`, `selftest.sh`, then `hdiutil verify dist/FocusFlow.dmg`.
  4. Tag `v<version>`, assets `FocusFlow-<version>.dmg`, `FocusFlow-<version>.dmg.sha256`, `LICENSE`.
  5. Notes in Bulgarian: Ново / Подобрения / Поправки / Обновяване / Известни ограничения / Проверка. State honestly what was not verified.
- The repository is public: no secrets or personal data in files or commits.
- License: PolyForm Noncommercial 1.0.0. Bundled assets must allow redistribution inside the app.

## Open work (23-12-2026; update when it changes)

- **Real recordings instead of generated sounds.** The list of needed files and the licence rules are in `docs/SOUNDS.md`. Done: Marimba and all six nature/cafe ambients; brown noise stays generated. The other recordings have not been supplied.
- **Never checked live:** a real full-screen app, real Mac sleep and screen lock (smart pause and its dialog), notifications, launch at login, the uninstall button, the first-run/update dialog, how Liquid Glass looks, the Play/Pause key with headphones.
- **Not started:** notarization, English text in the DMG window.
