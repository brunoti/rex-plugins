# tern-omp

A [Rex](https://www.superlogical.com/rex) plugin for the [omp](https://github.com/can1357/oh-my-pi) sessions you run
in [Tern](https://stencil.so) panes: watch one live from Rex, or continue it in a Rex tab. The other direction
(Rex sessions from Tern) is [`rex-omp`](https://github.com/brunoti/tern-plugins/tree/main/plugins/rex-omp).

Built and tested on Rex 1.0.2-preview.2 (app 1.0.1), Tern 0.9.33 and omp 19.5.1, on macOS.

## Install

```sh
git clone https://github.com/brunoti/rex-plugins ~/.config/rex/rex-plugins
```

Add to `~/.config/rex/init.lua`, then run `rex config reload`:

```lua
require("rex-plugins.tern-omp").setup{}
-- optional keys
rex.bind("ctrl+space>o", "tern_omp")
```

No Remote Control needed: everything the plugin does is a server call in the session you ran it from.
[fzf](https://github.com/junegunn/fzf) is optional (a numbered menu stands in for it).

## Use

Palette actions (category **Tern omp**):

| Action | Does |
| --- | --- |
| **Tern: Watch omp session…** (`tern_omp_watch`) | Pick a session; a read-only mirror of its Tern pane opens beside the focused pane. |
| **Tern: Continue omp session…** (`tern_omp_continue`) | Pick a session; `omp --resume <session file>` opens in a new tab, in the session's folder. |
| **Tern: omp sessions…** (`tern_omp`) | Pick a session, then Watch, Continue or copy its resume command. |

The picker lists working sessions first, then idle ones (with how long they have been quiet), each with its
Tern session, tab and folder.

**Watch** redraws the Tern pane about once a second, cut to the mirror's size (header: state, title). An omp
that draws plain terminal output is shown with its colours; an omp that draws through a Tern surface shows that
surface's text, wrapped and uncoloured. Nothing typed in the mirror reaches Tern; `q` or Ctrl-C closes it. Watch
on a session that already has a mirror focuses that mirror.

**Continue** while omp still runs in Tern asks first. A second omp on the same file forks it (omp saves the Rex
side to a new session file, so the two never mix), so you can **Continue here as a fork**, **Watch it instead**,
or **Copy the resume command** (`cd <folder> && omp --resume <file>`) to run after you quit omp in Tern.

From the CLI, `pane=` skips the picker and `fork=true` skips the question:

```sh
rex do tern_omp_watch pane=923417968643
rex do tern_omp_continue pane=923417968643 fork=true
```

## Options

```lua
require("rex-plugins.tern-omp").setup{
  picker = "float",                  -- "native" asks in Rex's command palette (rex.ui) instead
  bounds = { 0.15, 0.1, 0.7, 0.8 },  -- the float picker's x, y, width, height, as fractions of the window
  tern   = nil,                      -- the Tern CLI; default $TERN_BIN, tern on PATH, then Tern.app's
}
```

`picker = "native"` needs a Rex app that shows palette prompts. In testing, Rex for Mac 1.0.1 did not show them,
so the float is the default.

## How it finds sessions

One `tern inspect --json` lists every pane, and Tern records each pane's omp session file
(`omp_session_file`) and whether it is working. `tern process <pane> --json` confirms that omp is still the
pane's foreground program. A pane appears once its omp has saved a session (after the first message, or at once
for a resumed one); Tern drops it when omp exits.

## Files

| Path | What |
| --- | --- |
| `init.lua` | `setup`, the actions, Watch and Continue. |
| `model.lua` | Pure: Tern's JSON to sessions, picker rows, command lines, mirror frames. |
| `frame.lua` | `rex do` script: one mirror frame of a Tern pane. |
| `bin/tern-omp-watch` | The mirror loop. |
| `bin/tern-omp-pick` | The float picker; hands the answer back with `rex do`. |
| `test/` | Behaviour tests: `bash test/run.sh` at the repository root. |
