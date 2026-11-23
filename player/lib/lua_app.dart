import 'dart:convert';

import 'package:flutter_lua_bridge/flutter_lua_bridge.dart';
import 'package:flutter_lua_bridge_remote/flutter_lua_bridge_remote.dart';
import 'package:flutter_lua_bridge_ui/flutter_lua_bridge_ui.dart';
import 'package:flutter_lua_bridge_ui_cupertino/flutter_lua_bridge_ui_cupertino.dart';
import 'package:flutter_lua_bridge_ui_material/flutter_lua_bridge_ui_material.dart';
import 'package:material_ui/material_ui.dart';

import 'icons.dart';

/// A Lua app: its modules by name and the module that returns the first
/// screen. It is a `flutter_lua_bridge_remote` bundle, so a packaged app
/// carries it as `bundle.json` plus the module files.
class LuaApp {
  LuaApp({
    required this.name,
    required this.modules,
    this.entry = 'main',
    this.version = '1.0.0',
  }) : assert(modules.containsKey(entry), 'no entry module $entry');

  final String name;
  final String version;
  final String entry;

  /// Lua source by module name (`pages.detail` is `pages/detail.lua`).
  final Map<String, String> modules;

  /// The module of route [route]: `/` is [entry], `/pages/detail` is
  /// `pages.detail`.
  String? moduleOf(String route) {
    if (route == '/' || route.isEmpty) return entry;
    final module = route.replaceFirst(RegExp('^/'), '').replaceAll('/', '.');
    return modules.containsKey(module) ? module : null;
  }

  /// The files of the bundle: `bundle.json`, one file per module and
  /// `app.json` with the display name.
  Map<String, List<int>> toBundleFiles() {
    final manifest = LuaBundleManifest.fromSources(
      name: _bundleName(name),
      version: version,
      entry: entry,
      sources: modules,
      libraries: const ['core', 'material', 'cupertino'],
    );
    return {
      'app.json': utf8.encode(jsonEncode({'name': name})),
      'bundle.json': utf8.encode(manifest.toJson()),
      for (final MapEntry(key: module, value: file) in manifest.modules.entries)
        file.path: utf8.encode(modules[module]!),
    };
  }

  /// Reads a bundle written by [toBundleFiles], checking every module
  /// against its SHA-256.
  static Future<LuaApp> load(
    Future<List<int>> Function(String path) read, {
    String? name,
  }) async {
    final manifest = LuaBundleManifest.parse(
      utf8.decode(await read('bundle.json')),
    );
    final modules = <String, String>{};
    for (final MapEntry(key: module, value: file) in manifest.modules.entries) {
      final bytes = await read(file.path);
      if (sha256Hex(bytes) != file.sha256) {
        throw FormatException('${file.path} does not match bundle.json');
      }
      modules[module] = utf8.decode(bytes);
    }
    return LuaApp(
      name: name ?? manifest.name,
      version: manifest.version,
      entry: manifest.entry,
      modules: modules,
    );
  }

  /// The bundle packaged into the app's assets under `lua_app/`.
  static Future<LuaApp> fromAssets(AssetBundle bundle) async {
    final info = jsonDecode(await bundle.loadString('lua_app/app.json'));
    return load((path) async {
      final data = await bundle.load('lua_app/$path');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }, name: (info as Map)['name'] as String?);
  }
}

/// A bundle name must be a file name segment.
String _bundleName(String name) {
  final cleaned = name.replaceAll(RegExp(r'[^\w.+-]'), '_');
  return RegExp(r'^\w').hasMatch(cleaned) ? cleaned : 'app_$cleaned';
}

/// The widget libraries of every Lua app: core (with [luaAppIcons]),
/// Material and Cupertino.
List<LuaWidgetLibrary> luaAppLibraries() => [
  coreLibrary(icons: luaAppIcons),
  materialLibrary(),
  cupertinoLibrary(),
];

/// Runs [app]: every route is a [LuaAppPage] with a runtime of its own,
/// so `Navigator.pushNamed("/pages/detail", { arguments = ... })` opens
/// module `pages.detail` as a new Lua instance.
class LuaAppHost extends StatefulWidget {
  const LuaAppHost({
    super.key,
    required this.app,
    this.onLog,
    this.onError,
    this.navigatorKey,
  });

  final LuaApp app;

  /// Receives what Lua `print`s.
  final void Function(String line)? onLog;

  /// Receives Lua errors.
  final void Function(Object error)? onError;

  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  State<LuaAppHost> createState() => _LuaAppHostState();
}

class _LuaAppHostState extends State<LuaAppHost> {
  final libraries = luaAppLibraries();

  Route<Object?>? _route(RouteSettings settings) {
    final module = widget.app.moduleOf(settings.name ?? '/');
    if (module == null) return null;
    return MaterialPageRoute(
      settings: settings,
      builder: (context) => LuaAppPage(
        app: widget.app,
        module: module,
        arguments: settings.arguments,
        libraries: libraries,
        onLog: widget.onLog,
        onError: widget.onError,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: widget.app.name,
    navigatorKey: widget.navigatorKey,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: Colors.indigo),
    onGenerateRoute: _route,
    onUnknownRoute: (settings) => MaterialPageRoute(
      builder: (context) => LuaErrorPage(
        error:
            '没有路由 ${settings.name}：它应该是一个模块，'
            '比如 /pages/detail 对应 pages/detail.lua',
      ),
    ),
  );
}

/// One screen: module [module] of [app] in a [LuaRuntime] of its own. The
/// other modules are available to `require`, `print` goes to [onLog], and
/// the script gets `props.arguments` and `props.route`.
class LuaAppPage extends StatefulWidget {
  const LuaAppPage({
    super.key,
    required this.app,
    required this.module,
    required this.libraries,
    this.arguments,
    this.onLog,
    this.onError,
  });

  final LuaApp app;
  final String module;
  final Object? arguments;
  final List<LuaWidgetLibrary> libraries;
  final void Function(String line)? onLog;
  final void Function(Object error)? onError;

  @override
  State<LuaAppPage> createState() => _LuaAppPageState();
}

class _LuaAppPageState extends State<LuaAppPage> {
  late final LuaRuntime runtime = _createRuntime();
  Object? _setupError;

  LuaRuntime _createRuntime() {
    final runtime = LuaRuntime.create(memoryLimit: 64 << 20);
    try {
      runtime['print'] = runtime.function((arguments) {
        widget.onLog?.call(arguments.map(_describe).join('\t'));
        for (final argument in arguments) {
          if (argument is LuaRef) argument.release();
        }
        return null;
      });
      _preload(runtime);
    } catch (error) {
      _setupError = error;
      widget.onError?.call(error);
    }
    return runtime;
  }

  /// Makes the app's modules available to `require`.
  void _preload(LuaRuntime runtime) {
    final register = runtime.load(
      'local name, fn = ...\npackage.preload[name] = fn',
      name: '=lua_app.preload',
    );
    try {
      for (final MapEntry(key: name, value: source)
          in widget.app.modules.entries) {
        if (name == widget.module) continue;
        final chunk = runtime.load(
          source,
          name: '@${name.replaceAll('.', '/')}.lua',
        );
        try {
          register.call([name, chunk]);
        } finally {
          chunk.release();
        }
      }
    } finally {
      register.release();
    }
  }

  static String _describe(Object? value) => switch (value) {
    null => 'nil',
    LuaTable() => 'table',
    LuaRef() => value.runtimeType.toString(),
    _ => '$value',
  };

  @override
  void dispose() {
    super.dispose();
    runtime.close();
  }

  @override
  Widget build(BuildContext context) {
    final setupError = _setupError;
    if (setupError != null) return LuaErrorPage(error: setupError);
    return LuaView(
      runtime: runtime,
      name: '@${widget.module.replaceAll('.', '/')}.lua',
      source: widget.app.modules[widget.module]!,
      libraries: widget.libraries,
      props: {'route': widget.module, 'arguments': widget.arguments},
      onError: (error, stack) => widget.onError?.call(error),
      fallback: (context, error) => LuaErrorPage(error: error),
    );
  }
}

/// Shows a Lua error in place of a screen.
class LuaErrorPage extends StatelessWidget {
  const LuaErrorPage({super.key, required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Lua 出错了'),
      backgroundColor: Colors.red.shade50,
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: SelectableText(
        '$error',
        style: const TextStyle(fontFamily: 'monospace', color: Colors.red),
      ),
    ),
  );
}
