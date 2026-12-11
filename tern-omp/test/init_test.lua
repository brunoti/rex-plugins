-- The actions against a fake rex and a fake Tern CLI.
local H = require("helper")
local assert_that = H.assert_that

local FILE = "/Users/me/.omp/agent/sessions/-p/2026_abc.jsonl"

-- World: Tern answers by argv; rex records what the actions asked for.
local W
local function reset(opts)
	W = {
		calls = {},
		picks = opts.picks or {},
		asked = {},
		blocks = opts.blocks or {},
		inspect = {
			sessions = { { name = "Default", tabs = { { number = 2, blocks = { { id = 42 } } } } } },
			panes = { { pane = 42, title = "OCRI", cwd = "/p", omp_session_file = FILE, working = opts.working == true } },
		},
		foreground = opts.foreground or { name = "omp", argv = { "omp" }, cwd = "/p" },
	}
end

local actions = {}
rex = {
	action = function(a)
		-- Rex refuses an action whose fields have the wrong type.
		for _, k in ipairs({ "name", "title", "category", "keywords", "description" }) do
			assert(a[k] == nil or type(a[k]) == "string", "rex.action: field " .. k .. " must be a string")
		end
		actions[a.name] = a
	end,
	exec = function(argv)
		table.insert(W.calls, table.concat(argv, " "))
		if argv[2] == "inspect" then
			return { ok = true, stdout = W.inspect }
		elseif argv[2] == "process" then
			return { ok = true, stdout = { foreground = W.foreground } }
		end
		return { ok = true, stdout = "" }
	end,
	json = {
		decode = function(v)
			return v
		end,
	},
	layout = {
		block = function(b)
			return { block = b }
		end,
	},
	ui = {
		pick = function(q)
			table.insert(W.asked, q.title)
			return table.remove(W.picks, 1), "cancelled"
		end,
		input = function() end,
	},
	session = {
		list_blocks = function()
			return { blocks = W.blocks }
		end,
		focus_block = function(a)
			W.focused = a.block_id
			return {}
		end,
		new_split = function(a)
			W.split = a
			return { block_ids = { "block:new" } }
		end,
		new_window = function(a)
			W.window = a
			return { window_id = "window:new" }
		end,
		new_layer = function(a)
			W.layer = a
			return { layer_id = "layer:new" }
		end,
	},
}

local plugin = require("rex-plugins.tern-omp")
plugin.setup({ tern = "/bin/tern", picker = "native" })
local ctx = { session_id = "session:s", block_id = "block:here" }

assert_that({
	given = "setup",
	should = "define the three palette actions in the Tern omp category",
	actual = {
		actions.tern_omp_watch.title,
		actions.tern_omp_continue.title,
		actions.tern_omp.title,
		actions.tern_omp.category,
	},
	expected = { "Tern: Watch omp session…", "Tern: Continue omp session…", "Tern: omp sessions…", "Tern omp" },
})

do
	reset({ picks = { "42" } })
	local res = actions.tern_omp_watch.run(ctx, {})
	local cmd = W.split.layout.block.options.command
	assert_that({
		given = "Watch on a picked session",
		should = "split beside the focused block with a labelled mirror of that Tern pane",
		actual = {
			res.block_id,
			W.split.anchor_id,
			W.split.direction,
			W.split.focus,
			W.split.layout.block.label,
			cmd[1],
			string.match(cmd[2], "tern%-omp/bin/tern%-omp%-watch$") ~= nil,
			cmd[3],
			cmd[4],
		},
		expected = { "block:new", "block:here", "horizontal", true, "tern-omp 42", "/bin/bash", true, "/bin/tern", "42" },
	})
end

do
	reset({ blocks = { { block_id = "block:mirror", label = "tern-omp 42" } } })
	actions.tern_omp_watch.run(ctx, { pane = "42" })
	assert_that({
		given = "Watch with pane= on a session that already has a mirror",
		should = "focus the open mirror without asking or splitting",
		actual = { W.focused, W.split == nil, #W.asked },
		expected = { "block:mirror", true, 0 },
	})
end

do
	reset({ foreground = { name = "zsh", argv = { "-zsh" } } })
	local res = actions.tern_omp_continue.run(ctx, { pane = "42" })
	assert_that({
		given = "Continue on a session whose omp has ended in Tern",
		should = "open omp --resume in a new tab in its folder without asking",
		actual = { res.window_id, W.window.layout.block.options.command, W.window.layout.block.options.cwd, #W.asked },
		expected = { "window:new", { "omp", "--resume", FILE }, "/p", 0 },
	})
end

do
	reset({ working = true, picks = { "continue" } })
	actions.tern_omp_continue.run(ctx, { pane = "42" })
	assert_that({
		given = "Continue on a session omp still runs in Tern",
		should = "say so first, then open the fork when chosen",
		actual = { W.asked[1], W.window ~= nil },
		expected = { "omp is still open in Tern (working)", true },
	})
end

do
	reset({ picks = {} })
	local res = actions.tern_omp_continue.run(ctx, { pane = "42" })
	assert_that({
		given = "the still-running warning closed without a choice",
		should = "open nothing",
		actual = { res, W.window, W.split },
		expected = { nil, nil, nil },
	})
end

do
	reset({ picks = { "42", "copy" } })
	local res = actions.tern_omp.run(ctx, {})
	assert_that({
		given = "omp sessions, then Copy resume command",
		should = "copy the cd-and-resume line",
		actual = res.command,
		expected = "cd /p && omp --resume " .. FILE,
	})
end

do
	reset({})
	W.inspect.panes[1].omp_session_file = nil
	local ok, err = pcall(actions.tern_omp_watch.run, ctx, {})
	assert_that({
		given = "no Tern pane with an omp session",
		should = "fail with a message that says why",
		actual = { ok, string.match(err, "^No omp session in Tern") ~= nil },
		expected = { false, true },
	})
end

-- The default picker: a float that hands back with rex do.
plugin.setup({ tern = "/bin/tern" })

do
	reset({ working = true })
	local res = actions.tern_omp_continue.run(ctx, {})
	local cmd = W.layer.layout.block.options.command
	local f = io.open(cmd[4], "r")
	local list = f and f:read("*a") or ""
	if f then
		f:close()
		os.remove(cmd[4])
	end
	assert_that({
		given = "Continue from the palette with the default picker",
		should = "open a focused float running the picker on this session and block, with the list in a file",
		actual = {
			res.layer_id,
			W.layer.focus,
			string.match(cmd[2], "tern%-omp/bin/tern%-omp%-pick$") ~= nil,
			cmd[3],
			cmd[5],
			cmd[6],
			list,
			#W.asked,
		},
		expected = {
			"layer:new",
			true,
			true,
			"continue",
			"session:s",
			"block:here",
			"42\t1\tOCRI\tworking · tab 2 · /p · Tern · Default\tcd /p && omp --resume " .. FILE .. "\n",
			0,
		},
	})
end

do
	reset({})
	local ok, err = pcall(actions.tern_omp_continue.run, ctx, { pane = "42" })
	assert_that({
		given = "Continue with pane= on a session omp still runs, without fork",
		should = "refuse and name fork=true instead of asking",
		actual = { ok, err, W.window, #W.asked },
		expected = { false, "omp is still open in Tern pane 42: pass fork=true to continue it here as a fork", nil, 0 },
	})
end

do
	reset({})
	actions.tern_omp_continue.run(ctx, { pane = "42", fork = true })
	assert_that({
		given = "Continue with pane= and fork=true, as the float hands it back",
		should = "open omp --resume in a new tab",
		actual = W.window.layout.block.options.command,
		expected = { "omp", "--resume", FILE },
	})
end

H.finish()
