local H = require("helper")
local model = require("rex-plugins.tern-omp.model")
local assert_that = H.assert_that

local FILE = "/Users/me/.omp/agent/sessions/-p/2026-12-10T21-32-39-940Z_01a261df-6484-776b.jsonl"

-- `tern inspect --json` with one session and the given tabs ({ number, pane, pane fields }).
local function inspect(tabs, name)
	local doc = { sessions = { { id = 4, name = name or "Default", tabs = {} } }, panes = {} }
	for _, t in ipairs(tabs) do
		table.insert(doc.sessions[1].tabs, { number = t.number, blocks = { { id = t.pane, title = "zsh", cwd = "/b" } } })
		local p = { pane = t.pane, title = "π: \239\129\128 OCRI: Serve", cwd = "/Users/me/p", omp_session_file = FILE, working = false, quiet_ms = 40644 }
		for k, v in pairs(t.fields or {}) do
			p[k] = v
		end
		table.insert(doc.panes, p)
	end
	return doc
end

local function omp_fg(argv)
	return { pane = 1, foreground = { pid = 7, name = "omp", argv = argv or { "omp" }, cwd = "/Users/me/q" } }
end

do
	local got = model.parse(inspect({ { number = 3, pane = 923417968643 } }))
	local e = model.apply_process(got[1], omp_fg())
	assert_that({
		given = "a Tern pane whose omp saved a session and still runs",
		should = "read its pane id, file, id, clean title and live state, with the foreground's folder",
		actual = { e.pane, e.file, e.id, e.title, e.live, e.state, e.omp, e.cwd, e.tab },
		expected = { "923417968643", FILE, "01a261df-6484-776b", "OCRI: Serve", true, "idle", "omp", "/Users/me/q", 3 },
	})
end

do
	local e = model.parse(inspect({ { number = 1, pane = 10, fields = { working = true } } }))[1]
	model.apply_process(e, omp_fg({ "/opt/bin/omp", "--model", "x" }))
	assert_that({
		given = "a working omp started by its absolute path",
		should = "be working and resume with that omp",
		actual = { e.state, e.omp },
		expected = { "working", "/opt/bin/omp" },
	})
end

do
	local e = model.parse(inspect({ { number = 1, pane = 10 } }))[1]
	model.apply_process(e, { foreground = { pid = 8, name = "zsh", argv = { "-zsh" } } })
	assert_that({
		given = "a pane whose omp exited back to the shell",
		should = "keep the session as ended, not live",
		actual = { e.live, e.state, e.cwd },
		expected = { false, "ended", "/Users/me/p" },
	})
end

do
	local doc = inspect({
		{ number = 1, pane = 10, fields = { omp_session_file = "" } },
		{ number = 2, pane = 11, fields = { exited = 0 } },
		{ number = 3, pane = 12 },
	})
	doc.panes[3].omp_session_file = nil
	assert_that({
		given = "panes with no omp session, an exited pane and a null session field",
		should = "list none of them",
		actual = #model.parse(doc),
		expected = 0,
	})
end

do
	local got = model.parse(inspect({ { number = 1, pane = 10 }, { number = 2, pane = 11 }, { number = 3, pane = 12 } }))
	model.apply_process(got[1], {})
	model.apply_process(got[2], omp_fg())
	got[3].working = true
	model.apply_process(got[3], omp_fg())
	local order = {}
	for _, e in ipairs(model.sort(got)) do
		order[#order + 1] = e.pane .. ":" .. e.state
	end
	assert_that({
		given = "ended, idle and working sessions in tab order",
		should = "put working first, then idle, then ended",
		actual = order,
		expected = { "12:working", "11:idle", "10:ended" },
	})
end

assert_that({
	given = "an answer that is not tern inspect's",
	should = "return no entries and a reason",
	actual = { model.parse("oops") },
	expected = { nil, "unexpected answer from tern inspect" },
})

do
	local es = model.parse(inspect({ { number = 3, pane = 12 }, { number = 4, pane = 13, fields = { title = "zsh" } } }, "Work"))
	model.apply_process(es[1], omp_fg())
	model.apply_process(es[2], {})
	local items = model.pick_items(es, "/Users/me")
	assert_that({
		given = "an idle session and one whose omp ended",
		should = "show title, quiet time, tab and ~ folder, the Tern session on the right",
		actual = { items[1].id, items[1].title, items[1].subtitle, items[1].detail, items[2].title, items[2].subtitle },
		expected = { "12", "OCRI: Serve", "idle 40s · tab 3 · ~/q", "Tern · Work", "zsh", "omp ended · tab 4 · ~/p" },
	})
end

assert_that({
	given = "quiet times across units",
	should = "read as seconds, minutes, hours and days",
	actual = { model.ago(5000), model.ago(180000), model.ago(7200000), model.ago(172800000) },
	expected = { "5s", "3m", "2h", "2d" },
})

do
	local e = { omp = "omp", file = FILE, cwd = "/Users/me/my dir" }
	assert_that({
		given = "a session to continue",
		should = "resume its file, and quote the folder for the shell",
		actual = { model.continue_command(e), model.resume_shell(e) },
		expected = { { "omp", "--resume", FILE }, "cd '/Users/me/my dir' && omp --resume " .. FILE },
	})
end

assert_that({
	given = "a path with a quote",
	should = "single-quote it for the shell",
	actual = model.quote("/a b/it's"),
	expected = "'/a b/it'\\''s'",
})

assert_that({
	given = "a home prefix that is only a name prefix",
	should = "not abbreviate it",
	actual = model.tilde("/Users/meow/x", "/Users/me"),
	expected = "/Users/meow/x",
})

-- Frames

assert_that({
	given = "a coloured line wider than the mirror",
	should = "cut it at the width and keep its escape sequences",
	actual = model.crop("\27[1mhello\27[0m world", 7),
	expected = "\27[1mhello\27[0m w",
})

assert_that({
	given = "box-drawing and accented characters",
	should = "count each UTF-8 character as one cell",
	actual = model.crop("│ é→x", 3),
	expected = "│ é",
})

assert_that({
	given = "surface text longer than the mirror",
	should = "wrap it by characters and keep an empty line",
	actual = { model.wrap("abcdé", 2), model.wrap("", 4) },
	expected = { { "ab", "cd", "é" }, { "" } },
})

do
	local out = model.compose("one\ntwo\nthree\n\27[0m   \n\n", 10, 3, "Tern")
	local rows = {}
	for row in string.gmatch(out .. "\r\n", "(.-)\r\n") do
		rows[#rows + 1] = model.plain(row)
	end
	assert_that({
		given = "a screen with blank rows at the bottom and a 3-row mirror",
		should = "show the header, then the last non-blank rows, with no trailing newline",
		actual = { rows, string.sub(out, -2) ~= "\r\n" },
		expected = { { " Tern ", "two", "three" }, true },
	})
end

do
	local out = model.compose("abcdefgh", 3, 4, "T", true)
	local rows = {}
	for row in string.gmatch(out .. "\r\n", "(.-)\r\n") do
		rows[#rows + 1] = model.plain(row)
	end
	assert_that({
		given = "wrapped surface text taller than the mirror",
		should = "show its last wrapped rows",
		actual = rows,
		expected = { " T ", "abc", "def", "gh" },
	})
end

assert_that({
	given = "a working session's mirror",
	should = "name Tern, the state and the title in the header",
	actual = model.header({ state = "working", title = "OCRI" }),
	expected = "Tern · working · OCRI · read-only, q closes",
})

H.finish()
