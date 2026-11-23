import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'apk/apk_builder.dart';
import 'editor.dart';
import 'packager.dart';
import 'projects.dart';
import 'run_page.dart';

/// Edits, runs and packages one project.
class ProjectPage extends StatefulWidget {
  const ProjectPage({super.key, required this.project, required this.packager});

  final Project project;
  final Packager packager;

  @override
  State<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends State<ProjectPage> {
  final controller = LuaCodeController();
  late List<String> files = widget.project.files();
  late String current = files.first;
  Timer? _save;
  bool _dirty = false;

  Project get project => widget.project;

  @override
  void initState() {
    super.initState();
    controller.text = project.read(current);
    controller.addListener(_changed);
  }

  @override
  void dispose() {
    _flush();
    controller.dispose();
    super.dispose();
  }

  String _lastSaved = '';

  void _changed() {
    if (controller.text == _lastSaved) return;
    _dirty = true;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), _flush);
  }

  /// Saves the open file.
  void _flush() {
    _save?.cancel();
    if (!_dirty) return;
    project.write(current, controller.text);
    _lastSaved = controller.text;
    _dirty = false;
  }

  void _open(String path) {
    _flush();
    setState(() => current = path);
    _lastSaved = project.read(path);
    controller.value = TextEditingValue(text: _lastSaved);
  }

  Future<void> _run() async {
    _flush();
    final app = project.toApp();
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (context) => RunPage(app: app)));
  }

  Future<void> _newFile() async {
    final name = await _ask(
      context,
      title: '新建文件',
      hint: '比如 pages/about 或 util',
      helper:
          'pages/about 可以用 Navigator.pushNamed("/pages/about") 打开；'
          '其他模块用 require 引用',
    );
    if (name == null || name.trim().isEmpty) return;
    var path = name.trim().replaceAll('.', '/');
    if (path.endsWith('/lua')) path = path.substring(0, path.length - 4);
    if (!RegExp(r'^[A-Za-z_]\w*(/[A-Za-z_]\w*)*$').hasMatch(path)) {
      _snack('文件名只能用字母、数字和下划线，用 / 分隔目录');
      return;
    }
    path = '$path.lua';
    if (!files.contains(path)) {
      final module = path.substring(0, path.length - 4).replaceAll('/', '.');
      project.write(
        path,
        path.startsWith('pages/')
            ? '-- 用 Navigator.pushNamed("/${path.substring(0, path.length - 4)}") 打开\n'
                  'return App {\n'
                  '  view = function(store, props)\n'
                  '    return Scaffold {\n'
                  '      appBar = AppBar { title = Text { "$module" } },\n'
                  '      body = Center { child = Text { "新页面" } },\n'
                  '    }\n'
                  '  end,\n'
                  '}\n'
            : '-- 用 require("$module") 引用\nlocal M = {}\n\nreturn M\n',
      );
    }
    setState(() => files = project.files());
    _open(path);
  }

  Future<void> _deleteFile() async {
    if (current == 'main.lua') {
      _snack('main.lua 是第一个页面，不能删除');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除 $current？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _dirty = false;
    project.deleteFile(current);
    setState(() => files = project.files());
    _open('main.lua');
  }

  Future<void> _settings() async {
    final updated = await showDialog<ProjectSettings>(
      context: context,
      builder: (context) => _SettingsDialog(settings: project.settings),
    );
    if (updated == null) return;
    setState(() => project.settings = updated);
    project.saveSettings();
  }

  Future<void> _package() async {
    _flush();
    final steps = <String>[];
    File? result;
    Object? error;
    var started = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          if (!started) {
            started = true;
            () async {
              try {
                final template = await Packager.loadTemplate(rootBundle);
                result = await widget.packager.package(
                  project,
                  template,
                  progress: (step) => setDialogState(() => steps.add(step)),
                );
              } catch (e) {
                error = e;
              }
              if (context.mounted) setDialogState(() {});
            }();
          }
          final done = result != null || error != null;
          return AlertDialog(
            title: const Text('打包 APK'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${project.settings.label}  ${project.settings.packageName}  '
                  'v${project.settings.versionName}（${project.settings.versionCode}）',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                for (final step in steps) Text('• $step'),
                if (!done)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator(),
                  ),
                if (error != null)
                  Text('$error', style: const TextStyle(color: Colors.red)),
                if (result != null) SelectableText('已保存到 ${result!.path}'),
              ],
            ),
            actions: [
              if (done)
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('关闭'),
                ),
              if (result != null && Platform.isAndroid)
                FilledButton.icon(
                  icon: const Icon(Icons.install_mobile),
                  label: const Text('安装'),
                  onPressed: () => installApk(result!),
                ),
            ],
          );
        },
      ),
    );
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(project.settings.label, style: const TextStyle(fontSize: 16)),
            Text(current, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '运行',
            icon: const Icon(Icons.play_arrow, color: Colors.green),
            onPressed: _run,
          ),
          IconButton(
            tooltip: '打包 APK',
            icon: const Icon(Icons.inventory_2),
            onPressed: _package,
          ),
          PopupMenuButton<String>(
            onSelected: (value) => switch (value) {
              'new' => _newFile(),
              'delete' => _deleteFile(),
              _ => _settings(),
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'new', child: Text('新建文件')),
              PopupMenuItem(value: 'delete', child: Text('删除当前文件')),
              PopupMenuItem(value: 'settings', child: Text('应用设置（名称、包名、版本）')),
            ],
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: ListView(
            children: [
              ListTile(
                title: Text(project.settings.label),
                subtitle: Text(project.settings.packageName),
              ),
              const Divider(),
              for (final path in files)
                ListTile(
                  dense: true,
                  leading: Icon(
                    path.startsWith('pages/') ? Icons.web : Icons.code,
                  ),
                  title: Text(path),
                  selected: path == current,
                  onTap: () {
                    Navigator.pop(context);
                    _open(path);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('新建文件'),
                onTap: () {
                  Navigator.pop(context);
                  _newFile();
                },
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(child: CodeEditor(controller: controller)),
          SymbolBar(controller: controller),
        ],
      ),
    );
  }
}

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog({required this.settings});

  final ProjectSettings settings;

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  late final label = TextEditingController(text: widget.settings.label);
  late final package = TextEditingController(text: widget.settings.packageName);
  late final versionName = TextEditingController(
    text: widget.settings.versionName,
  );
  late final versionCode = TextEditingController(
    text: '${widget.settings.versionCode}',
  );
  String? _error;

  void _save() {
    final code = int.tryParse(versionCode.text);
    if (!ApkSpec.isValidPackageName(package.text)) {
      setState(() => _error = '包名要像 com.example.app：至少两段，字母开头');
    } else if (code == null || code < 1) {
      setState(() => _error = '版本号要是正整数');
    } else if (label.text.trim().isEmpty) {
      setState(() => _error = '应用名不能为空');
    } else {
      Navigator.pop(
        context,
        ProjectSettings(
          label: label.text.trim(),
          packageName: package.text,
          versionName: versionName.text.trim().isEmpty
              ? '1.0.0'
              : versionName.text.trim(),
          versionCode: code,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('应用设置'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: label,
          decoration: const InputDecoration(labelText: '应用名'),
        ),
        TextField(
          controller: package,
          decoration: const InputDecoration(
            labelText: '包名',
            helperText: '安装后的唯一标识；改了包名就是另一个 App',
          ),
        ),
        TextField(
          controller: versionName,
          decoration: const InputDecoration(labelText: '版本名'),
        ),
        TextField(
          controller: versionCode,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: '版本号',
            helperText: '覆盖安装时要比旧版本大',
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: const TextStyle(color: Colors.red)),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _save, child: const Text('保存')),
    ],
  );
}

/// Asks for one line of text.
Future<String?> _ask(
  BuildContext context, {
  required String title,
  String? hint,
  String? helper,
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: hint,
          helperText: helper,
          helperMaxLines: 3,
        ),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}
