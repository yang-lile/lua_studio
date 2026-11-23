import 'package:lua_player/lua_app.dart';
import 'package:material_ui/material_ui.dart';

/// Runs a project as an app, with a console for `print` and errors.
class RunPage extends StatefulWidget {
  const RunPage({super.key, required this.app});

  final LuaApp app;

  @override
  State<RunPage> createState() => _RunPageState();
}

class _RunPageState extends State<RunPage> {
  final List<(bool error, String text)> _lines = [];
  bool _console = false;
  int _run = 0;

  void _log(String line, {bool error = false}) {
    if (!mounted) return;
    // print and errors can arrive while a Lua view builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _lines.add((error, line));
        if (error) _console = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final errors = _lines.where((l) => l.$1).length;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 44,
        title: Text(
          '运行：${widget.app.name}',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          IconButton(
            tooltip: '重新运行',
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(() {
              _run++;
              _lines.clear();
            }),
          ),
          IconButton(
            tooltip: '控制台',
            onPressed: () => setState(() => _console = !_console),
            icon: Badge(
              isLabelVisible: errors > 0,
              label: Text('$errors'),
              child: const Icon(Icons.terminal),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: LuaAppHost(
              key: ValueKey(_run),
              app: widget.app,
              onLog: _log,
              onError: (error) => _log('$error', error: true),
            ),
          ),
          if (_console)
            SizedBox(
              height: 180,
              child: Material(
                color: const Color(0xFF1E1E1E),
                child: _lines.isEmpty
                    ? const Center(
                        child: Text(
                          'print(...) 的输出和错误会显示在这里',
                          style: TextStyle(color: Colors.white54),
                        ),
                      )
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(8),
                        itemCount: _lines.length,
                        itemBuilder: (context, index) {
                          final (error, text) =
                              _lines[_lines.length - 1 - index];
                          return SelectableText(
                            text,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: error ? Colors.redAccent : Colors.white,
                            ),
                          );
                        },
                      ),
              ),
            ),
        ],
      ),
    );
  }
}
