// Lua Studio: write Lua apps on the device, run them, and package them as
// APKs (see packager.dart). Projects live in the app's documents directory.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'home_page.dart';
import 'packager.dart';
import 'projects.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final String documents, support, output;
  try {
    (documents, support, output) = await _directories();
  } catch (error) {
    // Show the failure instead of a black screen.
    runApp(MaterialApp(home: Scaffold(body: Center(child: Text('$error')))));
    return;
  }
  runApp(
    LuaStudioApp(
      store: ProjectStore(Directory('$documents/lua_studio/projects')),
      packager: Packager(
        keyDirectory: Directory('$support/signing'),
        outputDirectory: Directory('$output/lua_studio_apks'),
      ),
    ),
  );
}

/// Where projects, the signing key and APKs go. On Android the activity
/// answers (`lua_studio/apk`); on desktop the home directory is the app's
/// sandbox container on macOS.
Future<(String, String, String)> _directories() async {
  if (Platform.isAndroid) {
    final paths = (await const MethodChannel(
      'lua_studio/apk',
    ).invokeMapMethod<String, String>('directories'))!;
    return (paths['documents']!, paths['support']!, paths['output']!);
  }
  final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
  return (
    '$home/Documents',
    '$home/Library/Application Support/lua_studio',
    '$home/Downloads',
  );
}

class LuaStudioApp extends StatelessWidget {
  const LuaStudioApp({super.key, required this.store, required this.packager});

  final ProjectStore store;
  final Packager packager;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Lua Studio',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: Colors.teal),
    home: HomePage(store: store, packager: packager),
  );
}
