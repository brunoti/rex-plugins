-- assert_that{ given, should, actual, expected }: prints `ok` or `not ok` (with both values) and
-- counts failures; finish() exits 1 when any failed. Values compare by their printed form.
local H = { failed = 0 }

local function show(v)
	if type(v) == "string" then
		return string.format("%q", v)
	end
	if type(v) ~= "table" then
		return tostring(v)
	end
	local keys = {}
	for k in pairs(v) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b)
		return tostring(a) < tostring(b)
	end)
	local parts = {}
	for _, k in ipairs(keys) do
		parts[#parts + 1] = tostring(k) .. "=" .. show(v[k])
	end
	return "{" .. table.concat(parts, ", ") .. "}"
end
H.show = show

function H.assert_that(t)
	local a, e = show(t.actual), show(t.expected)
	if a == e then
		print("ok - given " .. t.given .. ": should " .. t.should)
	else
		H.failed = H.failed + 1
		print("not ok - given " .. t.given .. ": should " .. t.should .. "\n    expected: " .. e .. "\n    actual:   " .. a)
	end
end

function H.finish()
	if H.failed > 0 then
		print(H.failed .. " failed")
		os.exit(1)
	end
end

return H
