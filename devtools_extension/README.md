# Just Signals DevTools extension

The just_signals inspector as a tab in Flutter DevTools: the signals, computed
values and effects of the app DevTools is connected to, with their values,
links, run counts and times, the graph around one, a live log of changes, and
actions (set a value, notify, recompute, run or pause an effect). It talks to
the inspector service just_signals registers when an app creates its first
signal in a debug build (`lib/src/core/inspector_service.dart`, with the
registry in `inspector.dart` and the JSON forms in
`lib/src/devtools/inspector_wire.dart`).

This app is not published. Its build is: just_signals ships
`extension/devtools/` (this app compiled for the web, plus `config.yaml`), and
DevTools finds it there in every app that depends on just_signals.

## Build

Rebuild after changing this app or the inspector's wire format, and before
publishing just_signals:

```console
cd devtools_extension
flutter pub get
dart run tool/build.dart
dart run devtools_extensions validate --package=..
```

`tool/build.dart` runs `flutter build web` with the `flutter` on your PATH
(use the Flutter just_signals is tested with) and copies the result to
`../extension/devtools/build`. CanvasKit comes from the build itself, so the
tab works offline; debug symbols and the renderers a JavaScript build never
loads are left out, which keeps the package small. That folder is
git-ignored but published.

## Test

```console
flutter test
```

The tests run the tab against the inspector service of the test's own
isolate, through JSON as DevTools carries it (`test/support.dart`).
`tool/screenshots_test.dart` renders the tab to PNG files with real fonts:

```console
flutter test tool/screenshots_test.dart --dart-define=out=<folder>
```

## Try it

Run any app that depends on just_signals (by path) in debug mode, open
DevTools from the link `flutter run` prints (or "Dart: Open DevTools" in
VS Code), and choose the **just_signals** tab. DevTools asks once whether to
enable the extension.

If the tab is missing in an app that uses just_signals by path, delete that
app's `.dart_tool/extension_discovery/` folder and reload DevTools. DevTools
keeps the list of the app's extensions there and reads it again only when the
app's `package_config.json` changes, so an extension added to a path
dependency after the list was made goes unseen.

DevTools labels an extension's tab with its package name and allows only
lowercase letters, digits and underscores there, so the tab reads
`just_signals`; the inspector inside it is titled "Just Signals".

While developing this app, run it in the simulated DevTools environment and
paste the VM service URI of a running app:

```console
flutter run -d chrome --dart-define=use_simulated_environment=true
```
