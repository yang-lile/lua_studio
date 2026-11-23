# lua_player

The template every APK of [Lua Studio](../studio) is built from. It runs
the Lua bundle under `assets/lua_app/` (a `flutter_lua_bridge_remote`
`bundle.json`, the modules and `app.json` with the display name):

- `/` is the entry module `main`; `Navigator.pushNamed("/pages/detail")`
  opens module `pages.detail` as a new route, in a `LuaRuntime` of its own;
- every module can `require` the others;
- the widgets are `coreLibrary` (with the icons of `lib/icons.dart`),
  `materialLibrary` and `cupertinoLibrary`.

`lib/lua_app.dart` (`LuaApp`, `LuaAppHost`) is shared with Lua Studio, which
runs projects with the same code it packages them with.

Lua Studio copies this app's release APK and replaces the bundle, the
package name, the label and the version, so the APK has to contain
everything a Lua app may use. Build it with
`studio/tool/build_player.sh`.
