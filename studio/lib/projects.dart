import 'dart:convert';
import 'dart:io';

import 'package:lua_player/lua_app.dart';

import 'templates.dart';

/// A Lua app being written: a directory with `project.json` and the Lua
/// modules (`main.lua`, `pages/detail.lua`, ...).
class Project {
  Project(this.directory, this.settings);

  final Directory directory;
  ProjectSettings settings;

  String get id => directory.uri.pathSegments.where((s) => s.isNotEmpty).last;

  File _file(String path) => File('${directory.path}/$path');

  /// The `.lua` files, relative paths with `/`, `main.lua` first.
  List<String> files() {
    final prefix = directory.path.length + 1;
    final paths = [
      for (final entity in directory.listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.lua'))
          entity.path.substring(prefix).replaceAll(r'\', '/'),
    ]..sort();
    if (paths.remove('main.lua')) paths.insert(0, 'main.lua');
    return paths;
  }

  String read(String path) => _file(path).readAsStringSync();

  void write(String path, String source) {
    final file = _file(path);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(source);
  }

  void deleteFile(String path) => _file(path).deleteSync();

  void saveSettings() => _file('project.json').writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert(settings.toJson()),
  );

  /// The project as a [LuaApp]: `pages/detail.lua` is module
  /// `pages.detail`, and `main.lua` the first screen.
  LuaApp toApp() => LuaApp(
    name: settings.label,
    version: settings.versionName,
    modules: {
      for (final path in files())
        path.substring(0, path.length - 4).replaceAll('/', '.'): read(path),
    },
  );
}

/// The packaging settings of a [Project].
class ProjectSettings {
  ProjectSettings({
    required this.label,
    required this.packageName,
    this.versionName = '1.0.0',
    this.versionCode = 1,
  });

  factory ProjectSettings.fromJson(Map<String, Object?> json) =>
      ProjectSettings(
        label: json['label'] as String? ?? 'Lua App',
        packageName: json['packageName'] as String? ?? 'com.example.luaapp',
        versionName: json['versionName'] as String? ?? '1.0.0',
        versionCode: (json['versionCode'] as num?)?.toInt() ?? 1,
      );

  String label;
  String packageName;
  String versionName;
  int versionCode;

  Map<String, Object?> toJson() => {
    'label': label,
    'packageName': packageName,
    'versionName': versionName,
    'versionCode': versionCode,
  };
}

/// The projects under [root].
class ProjectStore {
  ProjectStore(this.root);

  final Directory root;

  List<Project> list() {
    if (!root.existsSync()) return [];
    final projects = <Project>[];
    for (final entity in root.listSync()) {
      final file = File('${entity.path}/project.json');
      if (entity is! Directory || !file.existsSync()) continue;
      try {
        final json = jsonDecode(file.readAsStringSync());
        projects.add(
          Project(
            entity,
            ProjectSettings.fromJson(json as Map<String, Object?>),
          ),
        );
      } on FormatException {
        // Not a project.
      }
    }
    projects.sort((a, b) => a.settings.label.compareTo(b.settings.label));
    return projects;
  }

  /// Creates a project named [label] from [template].
  Project create(String label, LuaTemplate template) {
    final id = 'p${DateTime.now().millisecondsSinceEpoch}';
    final directory = Directory('${root.path}/$id')
      ..createSync(recursive: true);
    final project = Project(
      directory,
      ProjectSettings(label: label, packageName: 'com.example.lua.$id'),
    );
    template.files.forEach(project.write);
    project.saveSettings();
    return project;
  }

  void delete(Project project) => project.directory.deleteSync(recursive: true);
}
