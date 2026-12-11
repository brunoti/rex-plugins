-- Pure helpers (Lua 5.1, no rex.*): Tern's inspect/process JSON to omp sessions, picker rows, command
-- lines and the mirror's frames. The plugin, frame.lua and the tests all load this file.

local M = {}

local STATE_RANK = { working = 1, idle = 2, ended = 3 }

-- `s` single-quoted for a POSIX shell.
function M.quote(s)
	if string.match(s, "^[%w@%%+=:,./_-]+$") then
		return s
	end
	return "'" .. string.gsub(s, "'", "'\\''") .. "'"
end

-- A JSON number id as text, without an exponent (pane ids have 12+ digits).
function M.id_text(v)
	if type(v) == "number" then
		return string.format("%.0f", v)
	end
	return tostring(v)
end

-- The session id inside an omp session file name (`…_<id>.jsonl`), else the file's base name.
function M.session_id(file)
	local id = string.match(file, "_([%x%-]+)%.jsonl$")
	if id then
		return id
	end
	return string.match(file, "([^/]+)$") or file
end

-- A pane title without omp's `π: ` prefix and the Nerd Font icon in front of it.
function M.clean_title(title)
	local t = title or ""
	t = string.gsub(t, "^π:%s*", "")
	-- U+E000–U+F8FF (EE/EF xx xx) and planes 15–16 (F3 B0+ / F4): private-use glyphs.
	local b1, b2 = string.byte(t, 1, 2)
	if b1 == 0xEE or (b1 == 0xEF and b2 and b2 <= 0xA3) then
		t = string.sub(t, 4)
	elseif b1 == 0xF3 or b1 == 0xF4 then
		t = string.sub(t, 5)
	end
	t = string.gsub(t, "^%s+", "")
	t = string.gsub(t, "%s+$", "")
	return t
end

-- `path` with the home folder as `~`.
function M.tilde(path, home)
	if home and home ~= "" and string.sub(path, 1, #home) == home then
		local rest = string.sub(path, #home + 1)
		if rest == "" or string.sub(rest, 1, 1) == "/" then
			return "~" .. rest
		end
	end
	return path
end

-- Every Tern pane that has run omp, from `tern inspect --json`: Tern records the session file of the last
-- omp in each pane (`omp_session_file`) and whether it is working. `live` stays false until
-- M.apply_process sees omp in the pane's foreground. Exited panes are left out.
function M.parse(doc)
	if type(doc) ~= "table" then
		return nil, "unexpected answer from tern inspect"
	end
	local panes = {}
	for _, p in ipairs(type(doc.panes) == "table" and doc.panes or {}) do
		if type(p) == "table" and p.pane ~= nil then
			panes[M.id_text(p.pane)] = p
		end
	end
	local out = {}
	for s_index, s in ipairs(type(doc.sessions) == "table" and doc.sessions or {}) do
		for _, t in ipairs(type(s.tabs) == "table" and s.tabs or {}) do
			for _, b in ipairs(type(t.blocks) == "table" and t.blocks or {}) do
				local pane = M.id_text(b.id)
				local p = panes[pane]
				local file = p and p.omp_session_file
				if type(file) == "string" and file ~= "" and p.exited == nil and b.exited == nil then
					out[#out + 1] = {
						pane = pane,
						session = type(s.name) == "string" and s.name ~= "" and s.name or "Tern",
						session_index = s_index,
						tab = tonumber(t.number) or 0,
						title = M.clean_title(type(p.title) == "string" and p.title or b.title),
						cwd = type(p.cwd) == "string" and p.cwd or (type(b.cwd) == "string" and b.cwd or ""),
						file = file,
						id = M.session_id(file),
						working = p.working == true,
						quiet_ms = tonumber(p.quiet_ms),
						live = false,
						omp = "omp",
						state = "ended",
					}
				end
			end
		end
	end
	return out, nil
end

-- Marks `e` live when `tern process PANE --json` shows omp in the foreground, and takes that omp's path
-- when it is absolute (else `omp`, found on the shell's PATH).
function M.apply_process(e, proc)
	local fg = type(proc) == "table" and proc.foreground or nil
	local argv = type(fg) == "table" and type(fg.argv) == "table" and fg.argv or {}
	local first = type(argv[1]) == "string" and argv[1] or ""
	local base = string.match(first, "([^/]+)$") or ""
	e.live = type(fg) == "table" and (fg.name == "omp" or base == "omp")
	if e.live then
		e.state = e.working and "working" or "idle"
		if string.sub(first, 1, 1) == "/" and base == "omp" then
			e.omp = first
		end
		if type(fg.cwd) == "string" and fg.cwd ~= "" then
			e.cwd = fg.cwd
		end
	else
		e.state = "ended"
	end
	return e
end

-- Tern's session order, then working, idle, ended, then tab order.
function M.sort(entries)
	table.sort(entries, function(a, b)
		if a.session_index ~= b.session_index then
			return a.session_index < b.session_index
		end
		local ra, rb = STATE_RANK[a.state] or 4, STATE_RANK[b.state] or 4
		if ra ~= rb then
			return ra < rb
		end
		if a.tab ~= b.tab then
			return a.tab < b.tab
		end
		return a.pane < b.pane
	end)
	return entries
end

-- How long ago, from milliseconds: `40s`, `3m`, `2h`, `1d`.
function M.ago(ms)
	if ms == nil then
		return nil
	end
	local s = math.floor(ms / 1000)
	if s < 60 then
		return s .. "s"
	elseif s < 3600 then
		return math.floor(s / 60) .. "m"
	elseif s < 86400 then
		return math.floor(s / 3600) .. "h"
	end
	return math.floor(s / 86400) .. "d"
end

-- One rex.ui.pick item per session; `id` is the Tern pane.
function M.pick_items(entries, home)
	local items = {}
	for _, e in ipairs(entries) do
		local state = e.state
		if state == "idle" and e.quiet_ms then
			state = "idle " .. M.ago(e.quiet_ms)
		elseif state == "ended" then
			state = "omp ended"
		end
		local parts = { state, "tab " .. e.tab }
		if e.cwd ~= "" then
			parts[#parts + 1] = M.tilde(e.cwd, home)
		end
		items[#items + 1] = {
			id = e.pane,
			title = e.title ~= "" and e.title or e.id,
			subtitle = table.concat(parts, " · "),
			detail = "Tern · " .. e.session,
			icon = "terminal",
		}
	end
	return items
end

-- omp resuming the session (argv for a Rex terminal block).
function M.continue_command(e)
	return { e.omp, "--resume", e.file }
end

-- The same, runnable from any shell (for the clipboard).
function M.resume_shell(e)
	local line = M.quote(e.omp) .. " --resume " .. M.quote(e.file)
	if e.cwd ~= "" then
		return "cd " .. M.quote(e.cwd) .. " && " .. line
	end
	return line
end

-- The float picker's list (bin/tern-omp-pick): one line per session, tab-separated:
-- pane, live (1/0), title, subtitle, resume command. Tabs and newlines in values become spaces.
function M.items_tsv(entries, home)
	local function field(s)
		return (string.gsub(tostring(s or ""), "[\t\r\n]", " "))
	end
	local lines = {}
	for i, item in ipairs(M.pick_items(entries, home)) do
		local e = entries[i]
		lines[#lines + 1] = table.concat({
			field(e.pane),
			e.live and "1" or "0",
			field(item.title),
			field(item.subtitle .. " · " .. item.detail),
			field(M.resume_shell(e)),
		}, "\t")
	end
	return table.concat(lines, "\n") .. (#lines > 0 and "\n" or "")
end

-- The label of a mirror block, so Watch finds one already open.
function M.watch_label(pane)
	return "tern-omp " .. pane
end

-- Mirror frames ---------------------------------------------------------------------------------------

local function char_len(c)
	if c >= 240 then
		return 4
	elseif c >= 224 then
		return 3
	elseif c >= 192 then
		return 2
	end
	return 1
end

-- `line` cut to `cols` printed cells. Escape sequences are kept and not counted; a UTF-8 character
-- counts as one cell (wide characters are rare in omp's screen).
function M.crop(line, cols)
	local out, width, i, n = {}, 0, 1, #line
	while i <= n do
		local c = string.byte(line, i)
		if c == 27 then
			local j = i + 1
			local kind = string.byte(line, j)
			if kind == 91 then -- CSI: ESC [ … final byte 0x40-0x7E
				j = j + 1
				while j <= n do
					local d = string.byte(line, j)
					if d >= 64 and d <= 126 then
						break
					end
					j = j + 1
				end
			elseif kind == 93 then -- OSC: ESC ] … BEL or ESC \
				j = j + 1
				while j <= n do
					local d = string.byte(line, j)
					if d == 7 then
						break
					end
					if d == 27 and string.byte(line, j + 1) == 92 then
						j = j + 1
						break
					end
					j = j + 1
				end
			end
			out[#out + 1] = string.sub(line, i, j)
			i = j + 1
		else
			local len = char_len(c)
			if width >= cols then
				break
			end
			out[#out + 1] = string.sub(line, i, i + len - 1)
			width = width + 1
			i = i + len
		end
	end
	return table.concat(out)
end

-- Plain text `line` broken into pieces of at most `cols` characters (for Tern surface text, which
-- has no screen width of its own). An empty line stays one empty piece.
function M.wrap(line, cols)
	local pieces, cur, width, i, n = {}, {}, 0, 1, #line
	while i <= n do
		local len = char_len(string.byte(line, i))
		if width >= cols then
			pieces[#pieces + 1] = table.concat(cur)
			cur, width = {}, 0
		end
		cur[#cur + 1] = string.sub(line, i, i + len - 1)
		width = width + 1
		i = i + len
	end
	pieces[#pieces + 1] = table.concat(cur)
	return pieces
end

-- The text of a line without its escape sequences.
function M.plain(line)
	local s = string.gsub(line, "\27%[[\48-\63]*[\32-\47]*[\64-\126]", "")
	s = string.gsub(s, "\27%][^\7\27]*\7", "")
	return s
end

-- The frame: `header` on the first row, then the last `rows - 1` lines of `text` (blank tail dropped),
-- each cut (or, with `wrap`, wrapped) to `cols` and cleared to the end of its row. No newline after
-- the last row, so the screen never scrolls.
function M.compose(text, cols, rows, header, wrap)
	local lines = {}
	local body_text = string.gsub(text or "", "\r\n", "\n")
	for line in string.gmatch(body_text .. "\n", "([^\n]*)\n") do
		if wrap then
			for _, piece in ipairs(M.wrap(line, cols)) do
				lines[#lines + 1] = piece
			end
		else
			lines[#lines + 1] = line
		end
	end
	while #lines > 0 and string.find(M.plain(lines[#lines]), "^%s*$") do
		lines[#lines] = nil
	end
	local body = math.max(rows - 1, 0)
	local first = math.max(#lines - body + 1, 1)
	local out = { "\27[0m\27[7m" .. M.crop(" " .. header .. " ", cols) .. "\27[0m\27[K" }
	for k = first, #lines do
		out[#out + 1] = M.crop(lines[k], cols) .. "\27[0m\27[K"
	end
	return table.concat(out, "\r\n")
end

-- The mirror's header: `Tern · working · title · read-only, q closes`.
function M.header(e)
	local parts = { "Tern" }
	if e.state and e.state ~= "" then
		parts[#parts + 1] = e.state
	end
	if e.title and e.title ~= "" then
		parts[#parts + 1] = e.title
	end
	parts[#parts + 1] = "read-only, q closes"
	return table.concat(parts, " · ")
end

return M
