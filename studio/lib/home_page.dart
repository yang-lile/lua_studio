import 'package:material_ui/material_ui.dart';

import 'packager.dart';
import 'project_page.dart';
import 'projects.dart';
import 'templates.dart';

/// The list of projects.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store, required this.packager});

  final ProjectStore store;
  final Packager packager;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late List<Project> projects = widget.store.list();

  void _reload() => setState(() => projects = widget.store.list());

  Future<void> _open(Project project) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            ProjectPage(project: project, packager: widget.packager),
      ),
    );
    _reload();
  }

  Future<void> _create() async {
    final result = await showDialog<(String, LuaTemplate)>(
      context: context,
      builder: (context) => const _NewProjectDialog(),
    );
    if (result == null) return;
    final project = widget.store.create(result.$1, result.$2);
    _reload();
    await _open(project);
  }

  Future<void> _delete(Project project) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除项目「${project.settings.label}」？'),
        content: const Text('它的所有 Lua 文件都会被删除。'),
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
    widget.store.delete(project);
    _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Lua Studio')),
    body: projects.isEmpty
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                const Icon(Icons.code, size: 48),
                const Text('还没有项目'),
                FilledButton.icon(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: const Text('新建项目'),
                ),
              ],
            ),
          )
        : ListView(
            children: [
              for (final project in projects)
                ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.apps)),
                  title: Text(project.settings.label),
                  subtitle: Text(
                    '${project.settings.packageName} · '
                    '${project.files().length} 个文件',
                  ),
                  onTap: () => _open(project),
                  trailing: IconButton(
                    tooltip: '删除',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(project),
                  ),
                ),
            ],
          ),
    floatingActionButton: projects.isEmpty
        ? null
        : FloatingActionButton.extended(
            onPressed: _create,
            icon: const Icon(Icons.add),
            label: const Text('新建项目'),
          ),
  );
}

class _NewProjectDialog extends StatefulWidget {
  const _NewProjectDialog();

  @override
  State<_NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends State<_NewProjectDialog> {
  final name = TextEditingController(text: '我的 App');
  LuaTemplate template = templates.first;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('新建项目'),
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: name,
            decoration: const InputDecoration(labelText: '应用名'),
          ),
          const SizedBox(height: 8),
          RadioGroup<LuaTemplate>(
            groupValue: template,
            onChanged: (value) => setState(() => template = value!),
            child: Column(
              children: [
                for (final t in templates)
                  RadioListTile<LuaTemplate>(
                    value: t,
                    title: Text(t.name),
                    subtitle: Text(t.description),
                    dense: true,
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          name.text.trim().isEmpty ? '我的 App' : name.text.trim(),
          template,
        )),
        child: const Text('创建'),
      ),
    ],
  );
}
