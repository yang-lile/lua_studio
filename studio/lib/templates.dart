/// A starting point for a new project.
class LuaTemplate {
  const LuaTemplate(this.name, this.description, this.files);

  final String name;
  final String description;

  /// Lua source by path.
  final Map<String, String> files;
}

const templates = [
  LuaTemplate('计数器', '一个页面、一个状态，最小的 App', {'main.lua': _counter}),
  LuaTemplate('待办清单', '列表、输入框、组件和本地状态', {'main.lua': _todo}),
  LuaTemplate('多页面', 'Navigator 跳转到 pages/ 下的页面并拿回结果', {
    'main.lua': _pagesMain,
    'pages/detail.lua': _pagesDetail,
    'util.lua': _pagesUtil,
  }),
  LuaTemplate('空白', '只有一个空的 Scaffold', {'main.lua': _blank}),
];

const _counter = r'''
-- 一个 Lua App：返回 App { store = 初始状态, view = 画界面的函数 }。
-- 改 store 里的值，读到它的部分会自动重新渲染。
return App {
  store = { count = 0 },
  view = function(store)
    return Scaffold {
      appBar = AppBar { title = Text { "计数器" } },
      body = Center { child = Column {
        mainAxisSize = MainAxisSize.min,
        spacing = 8,
        children = {
          Text { "你按了这么多次：" },
          Text { tostring(store.count), style = TextStyle { fontSize = 48, fontWeight = FontWeight.bold } },
        },
      } },
      floatingActionButton = FloatingActionButton {
        tooltip = "加一",
        onPressed = function()
          store.count = store.count + 1
          print("count =", store.count)
        end,
        child = Icon { Icons.add },
      },
    }
  end,
}
''';

const _todo = r'''
-- 每一项是一个组件：勾选一项只重新渲染这一项。
local TodoItem = ui.component(function(props)
  return function(props)
    local todo = props.todo
    return ListTile {
      leading = Checkbox {
        value = todo.done,
        onChanged = function(v) todo.done = v end,
      },
      title = Text {
        todo.title,
        style = TextStyle {
          decoration = todo.done and TextDecoration.lineThrough or TextDecoration.none,
          color = todo.done and Colors.grey or Colors.black,
        },
      },
      trailing = IconButton {
        icon = Icon { Icons.delete },
        onPressed = props.onDelete,
      },
    }
  end
end)

return App {
  store = {
    draft = "",
    todos = {
      { title = "试试勾选这一项", done = false },
      { title = "在下面输入新的待办", done = false },
    },
  },
  view = function(store)
    local items = {}
    for i, todo in ipairs(store.todos) do
      items[#items + 1] = TodoItem {
        key = todo.title .. i,
        todo = todo,
        onDelete = function() table.remove(store.todos, i) end,
      }
    end
    local left = 0
    for _, todo in ipairs(store.todos) do
      if not todo.done then left = left + 1 end
    end
    return Scaffold {
      appBar = AppBar { title = Text { "待办（还剩 " .. left .. " 项）" } },
      body = Column { children = {
        Expanded { child = ListView { children = items } },
        Padding {
          padding = EdgeInsets.all(12),
          child = TextField {
            text = store.draft,
            decoration = InputDecoration { hintText = "新的待办，回车添加", border = OutlineInputBorder {} },
            onChanged = function(v) store.draft = v end,
            onSubmitted = function(v)
              if v ~= "" then table.insert(store.todos, { title = v, done = false }) end
              store.draft = ""
            end,
          },
        },
      } },
    }
  end,
}
''';

const _pagesMain = r'''
-- 每个页面是一个模块：Navigator.pushNamed("/pages/detail") 打开
-- pages/detail.lua，它在一个新的 Lua 实例里运行。pushNamed 会等到
-- 那个页面 Navigator.pop(结果) 后才返回。
local util = require("util")

return App {
  store = { picked = "还没有选" },
  view = function(store)
    local tiles = {}
    for _, fruit in ipairs(util.fruits) do
      tiles[#tiles + 1] = ListTile {
        key = fruit,
        title = Text { fruit },
        trailing = Icon { Icons.chevron_right },
        onTap = function()
          local result = Navigator.pushNamed("/pages/detail", { arguments = { fruit = fruit } })
          if result then store.picked = result end
        end,
      }
    end
    return Scaffold {
      appBar = AppBar { title = Text { "多页面" } },
      body = Column { children = {
        Padding { padding = EdgeInsets.all(16), child = Text { "选中：" .. store.picked } },
        Expanded { child = ListView { children = tiles } },
      } },
    }
  end,
}
''';

const _pagesDetail = r'''
local util = require("util")

return App {
  store = { stars = 3 },
  view = function(store, props)
    local fruit = props.arguments.fruit
    local stars = {}
    for i = 1, 5 do
      stars[i] = IconButton {
        icon = Icon { i <= store.stars and Icons.star or Icons.star_border, color = Colors.amber },
        onPressed = function() store.stars = i end,
      }
    end
    return Scaffold {
      appBar = AppBar { title = Text { fruit } },
      body = Center { child = Column {
        mainAxisSize = MainAxisSize.min,
        spacing = 16,
        children = {
          Text { util.describe(fruit), style = TextStyle { fontSize = 18 } },
          Row { mainAxisSize = MainAxisSize.min, children = stars },
          FilledButton {
            onPressed = function() Navigator.pop(fruit .. " " .. store.stars .. " 星") end,
            child = Text { "选这个，返回" },
          },
        },
      } },
    }
  end,
}
''';

const _pagesUtil = r'''
-- 普通模块：用 require("util") 引用。
local M = {}

M.fruits = { "苹果", "香蕉", "樱桃" }

function M.describe(fruit)
  return "你正在看：" .. fruit
end

return M
''';

const _blank = r'''
return App {
  store = {},
  view = function(store)
    return Scaffold {
      appBar = AppBar { title = Text { "我的 App" } },
      body = Center { child = Text { "从这里开始" } },
    }
  end,
}
''';
