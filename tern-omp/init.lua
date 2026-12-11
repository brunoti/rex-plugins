-- tern-omp: watch or continue, from Rex, the omp sessions running in Tern panes.
--
--   require("rex-plugins.tern-omp").setup{}
--
-- Palette actions (category "Tern omp"): tern_omp_watch opens a read-only live mirror of a Tern pane beside
-- the focused block; tern_omp_continue opens `omp --resume <session file>` in a new Rex tab; tern_omp asks
-- which of the two (or copies the resume command). Each takes `pane=<Tern pane id>` to skip the picker;
-- tern_omp_continue takes `fork=true` to continue a session omp still runs in Tern without asking.
--
-- Pickers: picker = "float" (the default) lists in a floating terminal (fzf, else a numbered menu) that
-- hands the answer back with `rex do`; picker = "native" asks in Rex's command palette (rex.ui), which
-- needs a Rex app that shows palette prompts.
local NAME = ...
local model = require(NAME .. ".model")

local M = {}

local SHELL = "com.superlogical.terminal.shell"
local CATEGORY = "Tern omp"

-- This file's folder, for bin/ and frame.lua.
local DIR = (function()
	local src = debug.getinfo(1, "S").source or ""
	src = string.gsub(src, "^@", "")
	return string.match(src, "^(.*)/[^/]*$") or "."
end)()

local function exists(path)
	local f = io.open(path, "r")
	if f then
		f:close()
		return true
	end
	return false
end

-- The Tern CLI: setup's `tern`, $TERN_BIN, `tern` on PATH, then the one inside Tern.app.
local function tern_bin(opts)
	local want = opts.tern or os.getenv("TERN_BIN")
	if want and want ~= "" then
		return want
	end
	for dir in string.gmatch(os.getenv("PATH") or "", "[^:]+") do
		if exists(dir .. "/tern") then
			return dir .. "/tern"
		end
	end
	local home = os.getenv("HOME") or ""
	for _, c in ipairs({ "/usr/local/bin/tern", "/opt/homebrew/bin/tern", "/Applications/Tern.app/Contents/MacOS/tern", home .. "/Applications/Tern.app/Contents/MacOS/tern" }) do
		if exists(c) then
			return c
		end
	end
	error("Tern CLI not found: install Tern, or pass setup{ tern = \"/path/to/tern\" }", 0)
end

local function run_json(argv)
	local r, err = rex.exec(argv, { timeout = 10 })
	if r == nil then
		return nil, err
	end
	if not r.ok then
		return nil, (r.stderr ~= "" and r.stderr or r.stdout)
	end
	return rex.json.decode(r.stdout)
end

-- Every omp session Tern knows, live ones checked against the pane's foreground program.
local function scan(tern)
	local doc, err = run_json({ tern, "inspect", "--json" })
	if doc == nil then
		error("Could not list Tern panes: " .. tostring(err), 0)
	end
	local entries, why = model.parse(doc)
	if entries == nil then
		error(why, 0)
	end
	for _, e in ipairs(entries) do
		model.apply_process(e, (run_json({ tern, "process", e.pane, "--json" })))
	end
	return model.sort(entries)
end

-- The session in Tern pane `pane`.
local function find(entries, pane)
	for _, e in ipairs(entries) do
		if e.pane == tostring(pane) then
			return e
		end
	end
	error("No omp session in Tern pane " .. tostring(pane), 0)
end

-- The session picked in the palette; nil when the picker was closed.
local function native_pick(entries, title)
	local pane, why = rex.ui.pick({ title = title, placeholder = "Filter omp sessions", items = model.pick_items(entries, os.getenv("HOME")) })
	if pane == nil then
		if why ~= "cancelled" and why ~= "timeout" then
			error("Could not ask in the palette (" .. tostring(why) .. "): use setup{ picker = \"float\" }", 0)
		end
		return nil
	end
	return find(entries, pane)
end

-- The float picker over the active window, for `mode` (watch, continue or menu). It hands the answer
-- back to these actions, with pane= (and fork=true), against this session and block.
local function open_float(ctx, opts, mode, entries)
	local path = os.tmpname()
	local f = io.open(path, "w")
	if f == nil then
		error("Could not write the picker's list to " .. path, 0)
	end
	f:write(model.items_tsv(entries, os.getenv("HOME")))
	f:close()
	local res, err = rex.session.new_layer({
		bounds = opts.bounds or { 0.15, 0.1, 0.7, 0.8 },
		focus = true,
		layout = rex.layout.block({
			flavor = SHELL,
			label = "tern-omp picker",
			options = { command = { "/bin/bash", DIR .. "/bin/tern-omp-pick", mode, path, ctx.session_id or "", ctx.block_id or "" } },
		}),
	})
	if res == nil then
		os.remove(path)
		error("Could not open the picker: " .. tostring(err), 0)
	end
	return { layer_id = res.layer_id }
end

-- The mirror block of `pane`, if one is open in this session.
local function find_mirror(pane)
	local res = rex.session.list_blocks({})
	local label = model.watch_label(pane)
	for _, b in ipairs(type(res) == "table" and type(res.blocks) == "table" and res.blocks or {}) do
		if b.label == label then
			return b.block_id
		end
	end
	return nil
end

local function watch(ctx, tern, e)
	local open = find_mirror(e.pane)
	if open then
		rex.session.focus_block({ block_id = open })
		return { block_id = open }
	end
	local layout = rex.layout.block({
		flavor = SHELL,
		label = model.watch_label(e.pane),
		options = { command = { "/bin/bash", DIR .. "/bin/tern-omp-watch", tern, e.pane }, cwd = e.cwd ~= "" and e.cwd or nil },
	})
	local res, err = rex.session.new_split({ anchor_id = ctx.block_id, direction = "horizontal", side = "after", focus = true, layout = layout })
	if res == nil then
		error("Could not open the mirror: " .. tostring(err), 0)
	end
	return { block_id = res.block_ids and res.block_ids[1] }
end

local function continue_here(e)
	local layout = rex.layout.block({
		flavor = SHELL,
		options = { command = model.continue_command(e), cwd = e.cwd ~= "" and e.cwd or nil },
	})
	local res, err = rex.session.new_window({ layout = layout })
	if res == nil then
		error("Could not open a tab for omp: " .. tostring(err), 0)
	end
	return { window_id = res.window_id }
end

-- The resume command on the clipboard (pbcopy), else shown in the palette to copy by hand.
local function copy(e)
	local line = model.resume_shell(e)
	local r = exists("/usr/bin/pbcopy") and rex.exec({ "/usr/bin/pbcopy" }, { stdin = line, timeout = 5 }) or nil
	if r == nil or not r.ok then
		rex.ui.input({ title = "Resume command", value = line, confirm = "Done" })
	end
	return { command = line }
end

-- omp still runs in Tern: a second omp on the same file forks it (it saves to a new session file),
-- so say that first. The float picker asks before it hands over with fork=true.
local function continue_session(ctx, opts, tern, e, fork)
	if not e.live or fork then
		return continue_here(e)
	end
	if opts.picker ~= "native" then
		error("omp is still open in Tern pane " .. e.pane .. ": pass fork=true to continue it here as a fork", 0)
	end
	local choice = rex.ui.pick({
		title = "omp is still open in Tern (" .. e.state .. ")",
		items = {
			{ id = "continue", title = "Continue here as a fork", subtitle = "omp saves to a new session file; Tern's keeps its own", icon = "terminal" },
			{ id = "watch", title = "Watch it instead", subtitle = "read-only mirror", icon = "document" },
			{ id = "copy", title = "Copy the resume command", subtitle = "to run after quitting omp in Tern", icon = "link" },
		},
	})
	if choice == "continue" then
		return continue_here(e)
	elseif choice == "watch" then
		return watch(ctx, tern, e)
	elseif choice == "copy" then
		return copy(e)
	end
end

-- Watch, Continue or Copy for one session, asked in the palette.
local function native_menu(ctx, opts, tern, e)
	local choice = rex.ui.pick({
		title = e.title ~= "" and e.title or e.id,
		items = {
			{ id = "watch", title = "Watch", subtitle = "read-only mirror beside this pane", icon = "document" },
			{ id = "continue", title = "Continue", subtitle = "omp --resume in a new tab", icon = "terminal" },
			{ id = "copy", title = "Copy resume command", subtitle = e.file, icon = "link" },
		},
	})
	if choice == "watch" then
		return watch(ctx, tern, e)
	elseif choice == "continue" then
		return continue_session(ctx, opts, tern, e, false)
	elseif choice == "copy" then
		return copy(e)
	end
end

local TITLES = {
	watch = "Watch an omp session from Tern (read-only)",
	continue = "Continue an omp session from Tern in a new tab",
	menu = "omp sessions in Tern",
}

-- One action run: scan Tern, then pick (float or palette) unless args.pane names the session.
local function run(ctx, args, opts, mode)
	local tern = tern_bin(opts)
	local entries = scan(tern)
	if #entries == 0 then
		error("No omp session in Tern: Tern lists a pane while omp runs there, once it has saved a session.", 0)
	end
	local e
	if args.pane ~= nil then
		e = find(entries, args.pane)
	elseif opts.picker ~= "native" then
		return open_float(ctx, opts, mode, entries)
	else
		e = native_pick(entries, TITLES[mode])
		if e == nil then
			return nil
		end
	end
	if mode == "watch" then
		return watch(ctx, tern, e)
	elseif mode == "continue" then
		return continue_session(ctx, opts, tern, e, args.fork == true)
	end
	return native_menu(ctx, opts, tern, e)
end

function M.setup(opts)
	opts = opts or {}

	rex.action({
		name = "tern_omp_watch",
		title = "Tern: Watch omp session…",
		description = "A read-only live mirror of an omp session running in a Tern pane",
		category = CATEGORY,
		keywords = "omp tern mirror watch",
		args = { pane = "string?" },
		run = function(ctx, args)
			return run(ctx, args, opts, "watch")
		end,
	})

	rex.action({
		name = "tern_omp_continue",
		title = "Tern: Continue omp session…",
		description = "omp --resume, in a new tab, of a session from a Tern pane",
		category = CATEGORY,
		keywords = "omp tern resume continue",
		args = { pane = "string?", fork = "boolean?" },
		run = function(ctx, args)
			return run(ctx, args, opts, "continue")
		end,
	})

	rex.action({
		name = "tern_omp",
		title = "Tern: omp sessions…",
		description = "Watch, continue or copy the resume command of an omp session in Tern",
		category = CATEGORY,
		keywords = "omp tern",
		args = { pane = "string?" },
		run = function(ctx, args)
			return run(ctx, args, opts, "menu")
		end,
	})

	return M
end

return M
