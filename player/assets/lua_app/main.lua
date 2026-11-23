-- The default app of the player template. lua_studio replaces this
-- directory with the user's project when it packages an APK.
return App {
  store = { taps = 0 },
  view = function(store)
    return Scaffold {
      appBar = AppBar { title = Text { "Lua Player" } },
      body = Center { child = Column {
        mainAxisSize = MainAxisSize.min,
        spacing = 12,
        children = {
          Text { "这是打包模板自带的 Lua 程序", style = TextStyle { fontSize = 18 } },
          Text { "点了 " .. store.taps .. " 次" },
          FilledButton {
            onPressed = function() store.taps = store.taps + 1 end,
            child = Text { "点我" },
          },
        },
      } },
    }
  end,
}
