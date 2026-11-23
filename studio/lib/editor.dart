import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _keywords = {
  'and', 'break', 'do', 'else', 'elseif', 'end', 'false', 'for', //
  'function', 'goto', 'if', 'in', 'local', 'nil', 'not', 'or', 'repeat',
  'return', 'then', 'true', 'until', 'while',
};

final _token = RegExp(
  r'--\[(=*)\[[\s\S]*?(?:\]\1\]|$)' // long comment
  r'|--[^\n]*' // line comment
  r'|\[(=*)\[[\s\S]*?(?:\]\2\]|$)' // long string
  r'''|"(?:[^"\\\n]|\\.)*"?|'(?:[^'\\\n]|\\.)*'?''' // strings
  r'|0[xX][0-9a-fA-F]+|\d+(?:\.\d*)?(?:[eE][+-]?\d+)?' // numbers
  r'|[A-Za-z_]\w*', // names
);

/// Colors for the Lua tokens.
class LuaColors {
  const LuaColors({
    required this.comment,
    required this.string,
    required this.number,
    required this.keyword,
    required this.widget,
  });

  static const light = LuaColors(
    comment: Color(0xFF8A8F98),
    string: Color(0xFF2E7D32),
    number: Color(0xFFD84315),
    keyword: Color(0xFF6A1B9A),
    widget: Color(0xFF1565C0),
  );

  final Color comment, string, number, keyword, widget;
}

/// A [TextEditingController] that highlights Lua.
class LuaCodeController extends TextEditingController {
  LuaCodeController({super.text});

  LuaColors colors = LuaColors.light;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final source = text;
    final spans = <TextSpan>[];
    var last = 0;
    for (final match in _token.allMatches(source)) {
      if (match.start > last) {
        spans.add(TextSpan(text: source.substring(last, match.start)));
      }
      final token = match[0]!;
      spans.add(TextSpan(text: token, style: _style(token)));
      last = match.end;
    }
    if (last < source.length) spans.add(TextSpan(text: source.substring(last)));
    return TextSpan(style: style, children: spans);
  }

  TextStyle? _style(String token) {
    if (token.startsWith('--')) {
      return TextStyle(color: colors.comment, fontStyle: FontStyle.italic);
    }
    final first = token.codeUnitAt(0);
    if (first == 0x22 || first == 0x27 || first == 0x5b) {
      return TextStyle(color: colors.string);
    }
    if (first >= 0x30 && first <= 0x39) return TextStyle(color: colors.number);
    if (_keywords.contains(token)) {
      return TextStyle(color: colors.keyword, fontWeight: FontWeight.w600);
    }
    if (first >= 0x41 && first <= 0x5a) return TextStyle(color: colors.widget);
    return null;
  }

  /// Replaces the selection with [value], leaving the cursor after
  /// [cursorBack] characters from its end.
  void insert(String value, {int cursorBack = 0}) {
    final selection = this.selection.isValid
        ? this.selection
        : TextSelection.collapsed(offset: text.length);
    final updated = text.replaceRange(selection.start, selection.end, value);
    this.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(
        offset: selection.start + value.length - cursorBack,
      ),
    );
  }
}

/// Keeps the indentation of the previous line after a newline, and one
/// level more after a line that opens a block.
class _AutoIndent extends TextInputFormatter {
  static final _opens = RegExp(
    r'(\bthen|\bdo|\belse|\bfunction\s*[\w.:]*\s*\([^)]*\)|\brepeat|[{(])\s*$',
  );

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cursor = newValue.selection.baseOffset;
    final inserted = newValue.text.length - oldValue.text.length;
    if (inserted != 1 ||
        cursor <= 0 ||
        cursor > newValue.text.length ||
        newValue.text[cursor - 1] != '\n') {
      return newValue;
    }
    final lineStart = newValue.text.lastIndexOf('\n', max(0, cursor - 2)) + 1;
    final previous = newValue.text.substring(lineStart, cursor - 1);
    var indent = RegExp(r'^[ \t]*').firstMatch(previous)![0]!;
    if (_opens.hasMatch(previous)) indent += '  ';
    if (indent.isEmpty) return newValue;
    return TextEditingValue(
      text: newValue.text.replaceRange(cursor, cursor, indent),
      selection: TextSelection.collapsed(offset: cursor + indent.length),
    );
  }
}

/// A code editor: line numbers, no soft wrap, Lua highlighting, Tab
/// inserts two spaces.
class CodeEditor extends StatefulWidget {
  const CodeEditor({super.key, required this.controller, this.focusNode});

  final LuaCodeController controller;
  final FocusNode? focusNode;

  @override
  State<CodeEditor> createState() => _CodeEditorState();
}

class _CodeEditorState extends State<CodeEditor> {
  static const _style = TextStyle(
    fontFamily: 'monospace',
    fontFamilyFallback: ['Menlo', 'Courier New', 'Roboto Mono'],
    fontSize: 14,
    height: 1.4,
  );
  final _vertical = ScrollController();
  int _lines = 1;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_count);
    _count();
  }

  @override
  void didUpdateWidget(CodeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_count);
      widget.controller.addListener(_count);
      _count();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_count);
    _vertical.dispose();
    super.dispose();
  }

  void _count() {
    final lines = '\n'.allMatches(widget.controller.text).length + 1;
    if (lines != _lines) setState(() => _lines = lines);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => Scrollbar(
        controller: _vertical,
        child: SingleChildScrollView(
          controller: _vertical,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  color: theme.colorScheme.surfaceContainerHighest,
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
                  child: Text(
                    [for (var i = 1; i <= _lines; i++) '$i'].join('\n'),
                    textAlign: TextAlign.right,
                    style: _style.copyWith(color: theme.colorScheme.outline),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: LayoutBuilder(
                      builder: (context, _) => ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: max(0, constraints.maxWidth - 56),
                        ),
                        child: IntrinsicWidth(
                          child: Shortcuts(
                            shortcuts: const {
                              SingleActivator(LogicalKeyboardKey.tab):
                                  _IndentIntent(),
                            },
                            child: Actions(
                              actions: {
                                _IndentIntent: CallbackAction<_IndentIntent>(
                                  onInvoke: (_) =>
                                      widget.controller.insert('  '),
                                ),
                              },
                              child: TextField(
                                key: const Key('code'),
                                controller: widget.controller,
                                focusNode: widget.focusNode,
                                maxLines: null,
                                style: _style,
                                autocorrect: false,
                                enableSuggestions: false,
                                smartQuotesType: SmartQuotesType.disabled,
                                smartDashesType: SmartDashesType.disabled,
                                keyboardType: TextInputType.multiline,
                                inputFormatters: [_AutoIndent()],
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  isCollapsed: true,
                                  contentPadding: EdgeInsets.fromLTRB(
                                    8,
                                    12,
                                    24,
                                    12,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IndentIntent extends Intent {
  const _IndentIntent();
}

/// Buttons for the characters a phone keyboard hides.
class SymbolBar extends StatelessWidget {
  const SymbolBar({super.key, required this.controller});

  final LuaCodeController controller;

  static const _symbols = [
    ('⇥', '  ', 0),
    ('{ }', '{  }', 2),
    ('( )', '()', 1),
    ('" "', '""', 1),
    ('=', ' = ', 0),
    (',', ', ', 0),
    ('.', '.', 0),
    (':', ':', 0),
    ('[ ]', '[]', 1),
    ('#', '#', 0),
    ('..', ' .. ', 0),
    ('~=', ' ~= ', 0),
    ('--', '-- ', 0),
    ('end', 'end', 0),
    ('function', 'function() end', 4),
  ];

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final (label, text, back) in _symbols)
            TextButton(
              onPressed: () => controller.insert(text, cursorBack: back),
              child: Text(
                label,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ),
        ],
      ),
    ),
  );
}
