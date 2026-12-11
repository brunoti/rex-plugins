# rex-plugins

Plugins for [Rex](https://www.superlogical.com/rex), the multiplexer. Each one is a Lua module in its own folder,
loaded from `~/.config/rex/init.lua`:

```sh
git clone https://github.com/brunoti/rex-plugins ~/.config/rex/rex-plugins
```

```lua
require("rex-plugins.<plugin>").setup{}
```

then `rex config reload`.

| Plugin | What it does |
| --- | --- |
| [`tern-omp`](tern-omp) | Watch or continue, from Rex, the omp sessions running in Tern panes. |

## Develop

Rex runs Lua 5.1, so the tests do too (LuaJIT or lua5.1):

```sh
bash test/run.sh     # every <plugin>/test/*_test.lua, then shellcheck on bin/ scripts when installed
```

Tests use `test/helper.lua`: `assert_that({ given, should, actual, expected })`. Modules load as Rex loads them,
`rex-plugins.<plugin>.<module>`.

## License

MIT
