import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lua_player/lua_app.dart';
import 'package:lua_studio/editor.dart';
import 'package:lua_studio/home_page.dart';
import 'package:lua_studio/packager.dart';
import 'package:lua_studio/projects.dart';
import 'package:lua_studio/templates.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory root;
  setUp(() async => root = await Directory.systemTemp.createTemp('studio'));
  tearDown(() async => root.delete(recursive: true));

  test('projects keep their files and settings', () async {
    final store = ProjectStore(root);
    final project = store.create('水果', templates[2]);
    expect(project.files(), ['main.lua', 'pages/detail.lua', 'util.lua']);
    project.settings.packageName = 'com.example.fruit';
    project.saveSettings();

    final reloaded = store.list().single;
    expect(reloaded.settings.label, '水果');
    expect(reloaded.settings.packageName, 'com.example.fruit');
    final app = reloaded.toApp();
    expect(app.modules.keys, containsAll(['main', 'pages.detail', 'util']));
    expect(app.moduleOf('/pages/detail'), 'pages.detail');
    expect(app.moduleOf('/'), 'main');
    expect(app.moduleOf('/nope'), isNull);

    final files = app.toBundleFiles();
    final read = await LuaApp.load((path) async => files[path]!);
    expect(read.modules, app.modules);
  });

  for (final template in templates) {
    testWidgets('the ${template.name} template runs', (tester) async {
      final errors = <Object>[];
      await tester.pumpWidget(
        LuaAppHost(app: _app(template), onError: errors.add),
      );
      await tester.pumpAndSettle();
      expect(errors, isEmpty);
      expect(find.byType(LuaErrorPage), findsNothing);
    });
  }

  testWidgets('a page opens another module and gets its result', (
    tester,
  ) async {
    final logs = <String>[];
    await tester.pumpWidget(
      LuaAppHost(app: _app(templates[2]), onLog: logs.add),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('香蕉'));
    await tester.pumpAndSettle();
    expect(find.text('你正在看：香蕉'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.star_border).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('选这个，返回'));
    await tester.pumpAndSettle();
    expect(find.text('选中：香蕉 4 星'), findsOneWidget);
  });

  testWidgets('print reaches onLog', (tester) async {
    final logs = <String>[];
    await tester.pumpWidget(
      LuaAppHost(app: _app(templates[0]), onLog: logs.add),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
    expect(logs, ['count =\t1']);
  });

  testWidgets('a syntax error shows the error page', (tester) async {
    final errors = <Object>[];
    await tester.pumpWidget(
      LuaAppHost(
        app: LuaApp(name: 'x', modules: {'main': 'return App {'}),
        onError: errors.add,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LuaErrorPage), findsOneWidget);
    expect(errors.single.toString(), contains('main.lua'));
  });

  testWidgets('the editor indents new lines', (tester) async {
    final controller = LuaCodeController(text: 'if x then');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CodeEditor(controller: controller)),
      ),
    );
    await tester.tap(find.byKey(const Key('code')));
    await tester.pump();
    controller.selection = const TextSelection.collapsed(offset: 9);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'if x then\n',
        selection: TextSelection.collapsed(offset: 10),
      ),
    );
    await tester.pump();
    expect(controller.text, 'if x then\n  ');
    final span = controller.buildTextSpan(
      context: tester.element(find.byType(CodeEditor)),
      withComposing: false,
    );
    final keyword = span.children!.cast<TextSpan>().firstWhere(
      (s) => s.text == 'then',
    );
    expect(keyword.style!.color, LuaColors.light.keyword);
  });

  testWidgets('create a project, edit it and run it', (tester) async {
    tester.view
      ..physicalSize = const Size(1000, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = ProjectStore(Directory('${root.path}/projects'));
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          store: store,
          packager: Packager(
            keyDirectory: Directory('${root.path}/keys'),
            outputDirectory: Directory('${root.path}/out'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('新建项目'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '计数');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(find.text('main.lua'), findsOneWidget);

    // Edit the title, then run.
    final code = tester.widget<TextField>(find.byKey(const Key('code')));
    code.controller!.text = code.controller!.text.replaceFirst(
      'Text { "计数器" }',
      'Text { "改过的标题" }',
    );
    await tester.tap(find.byTooltip('运行'));
    await tester.pumpAndSettle();
    expect(find.text('改过的标题'), findsOneWidget);
    await tester.tap(find.byTooltip('加一'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('控制台'));
    await tester.pumpAndSettle();
    expect(find.text('count =\t1'), findsOneWidget);

    // The edit was saved.
    expect(store.list().single.read('main.lua'), contains('改过的标题'));
  });
}

LuaApp _app(LuaTemplate template) => LuaApp(
  name: template.name,
  modules: {
    for (final MapEntry(key: path, value: source) in template.files.entries)
      path.substring(0, path.length - 4).replaceAll('/', '.'): source,
  },
);
