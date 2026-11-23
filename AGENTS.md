# Repository guide

- `studio/` is the Lua Studio app, `player/` the template its APKs are made
  from; the root `pubspec.yaml` is the Dart workspace of both.
- Use `fvm flutter` / `fvm dart` (`.fvmrc`).
- flutter_lua_bridge comes from git at one commit: the `ref` of the five
  `dependency_overrides` in the root `pubspec.yaml`. Change them together,
  then rebuild the template.
- `studio/assets/player/lua_player.apk` is built by
  `studio/tool/build_player.sh` and never committed.
- `player/lib/lua_app.dart` is the runtime both apps share: what Lua Studio
  runs is what the APK runs. A widget, icon or library a Lua app may use has
  to be in `player/`.
- `studio/lib/apk/` writes APKs (ZIP, binary XML, v2 signing). Any change
  there must keep `test/apk_test.dart` passing with the template built and
  the Android build-tools installed (apksigner verify, aapt2 badging).
- Check before committing: `fvm flutter analyze` in both apps and
  `fvm flutter test` in `studio/`.
