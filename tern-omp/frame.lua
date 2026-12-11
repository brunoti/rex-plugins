-- One frame of a Tern pane for the read-only mirror (bin/tern-omp-watch), run as
-- `rex do frame.lua tern=TERN pane=PANE cols=N rows=N` (Lua 5.1). Writes the pane's live screen with its
-- colours, cut to the mirror's size. An omp that draws through a Tern surface leaves its output out of
-- the screen (`--surfaces` text is the screen's text plus the surface's), so then the surface text is
-- shown instead, wrapped and without colours.
local model = require("model")

local a = rex.args or {}
local tern = a.tern or "tern"
local pane = tostring(a.pane or "")
local cols = tonumber(a.cols) or 80
local rows = tonumber(a.rows) or 24

local function fail(title, detail)
	io.write("\27[0m\27[1m" .. model.crop(title, cols) .. "\27[0m\27[K\r\n" .. model.crop(detail or "", cols) .. "\27[0m\27[J")
end

local function run(argv)
	local r, err = rex.exec(argv, { timeout = 5 })
	if r == nil then
		return nil, err
	end
	if not r.ok then
		return nil, (r.stderr ~= "" and r.stderr or r.stdout)
	end
	return r.stdout, nil
end

local text, err = run({ tern, "inspect", "--json" })
if text == nil then
	fail("Tern is not answering", err)
	return nil
end
local entries = model.parse(rex.json.decode(text) or {}) or {}
local e
for _, x in ipairs(entries) do
	if x.pane == pane then
		e = x
	end
end
if e == nil then
	fail("Tern pane " .. pane .. " is gone", "q closes the mirror")
	return nil
end
local proc = run({ tern, "process", pane, "--json" })
model.apply_process(e, proc and rex.json.decode(proc) or nil)

local text_only = run({ tern, "capture", pane }) or ""
local with_surfaces = run({ tern, "capture", pane, "--surfaces" }) or ""
if #with_surfaces > #text_only then
	io.write(model.compose(string.sub(with_surfaces, #text_only + 1), cols, rows, model.header(e), true))
	return nil
end
local screen = run({ tern, "capture", pane, "--ansi" }) or ""
io.write(model.compose(screen, cols, rows, model.header(e)))
return nil
