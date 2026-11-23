// The player that every packaged Lua app is built from: it runs the Lua
// bundle under assets/lua_app/. lua_studio copies this app's APK, replaces
// that bundle, the package name and the label, and signs the result.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'lua_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    runApp(LuaAppHost(app: await LuaApp.fromAssets(rootBundle)));
  } catch (error) {
    runApp(MaterialApp(home: LuaErrorPage(error: error)));
  }
}
