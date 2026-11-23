# Lua Studio

Write a Lua app on the phone, run it, and package it as an installable APK,
in the spirit of AndroLua.

```sh
FLUTTER_CMD="fvm flutter" tool/build_player.sh   # the packaging template, once
fvm flutter run                                   # Android, or -d macos
```

- **Projects** are directories of Lua files with `project.json` (label,
  package name, version). New projects start from a template: counter, to-do
  list, multi-page app, blank.
- **Editor**: Lua highlighting, line numbers, automatic indentation, Tab, and
  a bar of the symbols a phone keyboard hides. Files are saved as you type.
  `main.lua` is the first screen; `pages/x.lua` opens with
  `Navigator.pushNamed("/pages/x")`; other modules are `require`d.
- **Run** shows the app as it will be installed (`LuaAppHost` of
  [`lua_player`](../player)), with a console for `print` and errors.
- **Package APK** builds the APK on the device; the Android SDK is not
  needed.

## How packaging works

`lib/apk/` does what AndroLua does, in Dart:

1. Copy the release APK of `lua_player`, the template in
   `assets/player/lua_player.apk`, dropping its signature files and its Lua
   bundle (`assets/flutter_assets/lua_app/`).
2. Add the project as a bundle there (`bundle.json` with SHA-256 sums, the
   modules, `app.json`).
3. Rewrite the binary `AndroidManifest.xml` (`axml.dart`): package name,
   label, version name and code, and the authorities and permissions derived
   from the package name. Component classes keep the template's package.
4. Write the ZIP again with stored entries aligned (16 KiB for `.so`, 4
   bytes otherwise, `zip.dart`), and sign it with APK Signature Scheme v2
   (`signer.dart`): RSA 2048 with SHA-256, a self-signed certificate, both
   generated on the device on first use and kept, so later versions install
   over earlier ones.

v2 is verified from Android 7.0, the template's `minSdk` (24). The output
goes to the app's external files directory on Android (with an Install
button that opens the system installer) and to Downloads on macOS.

Limits: every packaged app has the template's icon, its widgets and its
size (about 18 MB for arm64), and only arm64 devices are covered. A
different signing key per app, icons and other ABIs would be next steps.

## Tests

`test/apk_test.dart` builds an APK from the template and checks it with
`apksigner verify` and `aapt2 dump badging` when the Android build-tools are
installed (it skips without the template).
`LUA_APK_OUT=/tmp/app.apk fvm flutter test test/apk_test.dart` writes a
sample APK of the multi-page template. `test/studio_test.dart` runs every
template and the create, edit and run flow.
