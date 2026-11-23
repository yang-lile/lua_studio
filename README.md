# Lua Studio

Write a Lua app on your Android phone, run it, and package it as an
installable APK, in the spirit of AndroLua. The screens are written in a
Flutter-like Lua and rendered by Flutter through
[flutter_lua_bridge](https://github.com/yang-lile/flutter_lua_bridge):

```lua
return App {
  store = { count = 0 },
  view = function(store)
    return Scaffold {
      appBar = AppBar { title = Text { "Counter" } },
      body = Center { child = Text { tostring(store.count), style = TextStyle { fontSize = 48 } } },
      floatingActionButton = FloatingActionButton {
        onPressed = function() store.count = store.count + 1 end,
        child = Icon { Icons.add },
      },
    }
  end,
}
```

| Directory | What it is |
| --- | --- |
| [`studio/`](studio) | The Lua Studio app: projects, editor, run with a console, APK packaging on the device |
| [`player/`](player) | The template app every packaged APK is made from; it runs the Lua bundle under its assets |

## Build

The Flutter release is pinned in `.fvmrc`.

```sh
fvm flutter pub get
cd studio
FLUTTER_CMD="fvm flutter" tool/build_player.sh   # the packaging template
fvm flutter run                                   # on an Android phone (or -d macos)
```

`tool/build_player.sh` builds `player/` and copies its release APK into
`studio/assets/player/lua_player.apk` (not committed). Rebuild it whenever
`player/` or flutter_lua_bridge changes, before building Lua Studio.

## How packaging works

Lua Studio copies the template APK, replaces its Lua bundle, rewrites the
package name, label and version in the binary `AndroidManifest.xml`,
realigns the ZIP and signs it with APK Signature Scheme v2 using an RSA key
generated on the device. All of it is Dart (`studio/lib/apk/`); no Android
SDK is needed on the phone. See [`studio/README.md`](studio/README.md).

## Tests

```sh
cd studio && fvm flutter test
```

`test/apk_test.dart` checks packaged APKs with `apksigner` and `aapt2` when
the template and the Android build-tools are present, and skips otherwise.

## License

MIT, see [LICENSE](LICENSE).
