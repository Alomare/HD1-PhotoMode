-- Poses kept between launches, by name, and poses as files in the photo folder, which other mods can carry
-- (src/pose.lua describes the data).
local pose = obsidian.module("src/pose")

local M = {}

M.KEY = "pose/"

local function clean_name(name)
	name = tostring(name or ""):gsub("[%c\\/:*?\"<>|%.]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	return name ~= "" and name:sub(1, 40) or nil
end
M.clean_name = clean_name

-- The names, in order.
function M.names()
	local out = {}
	local ok, all = pcall(obsidian.storage.all)
	for k in pairs(ok and type(all) == "table" and all or {}) do
		if type(k) == "string" and k:sub(1, #M.KEY) == M.KEY then out[#out + 1] = k:sub(#M.KEY + 1) end
	end
	table.sort(out, function(a, b) return a:lower() < b:lower() end)
	return out
end

-- Answers the name it was kept under, or nil.
function M.save(name, data)
	name = clean_name(name)
	if not name then return nil end
	local ok = pcall(obsidian.storage.set, M.KEY .. name, pose.encode(data))
	return ok and name or nil
end

function M.load(name)
	local text = obsidian.storage.get(M.KEY .. name)
	return pose.decode(text)
end

function M.remove(name) pcall(obsidian.storage.set, M.KEY .. name, nil) end

local function path_of(folder, name) return folder .. "\\" .. name .. ".lua" end

-- Writes a pose to the photo folder. Answers the file's name, or nil.
function M.export(folder, name, data)
	name = clean_name(name)
	if not (folder and name) then return nil end
	local f = io.open(path_of(folder, name), "wb")
	if not f then return nil end
	f:write("-- A Helldiver's pose, saved by Photo Mode.\n", pose.encode(data))
	f:close()
	return name .. ".lua"
end

function M.import(folder, name)
	name = clean_name((tostring(name or ""):gsub("%.lua$", "")))
	if not (folder and name) then return nil end
	local f = io.open(path_of(folder, name), "rb")
	if not f then return nil end
	local text = f:read("*a")
	f:close()
	return pose.decode(text)
end

-- The skeleton at rest, facing ahead: standing straight, arms a little out.
function M.neutral()
	local data = pose.new()
	for _, name in ipairs(pose.NAMES) do
		if name ~= "root" and not name:find("attach", 1, true) then
			data.bones[name] = { r = pose.rest_turn(name), p = (name == "boss" or pose.CAPE[name]) and pose.rest_place(name) or nil }
		end
	end
	-- The skeleton at rest faces the other way than the game's animations: half a turn on the spot.
	local boss = data.bones.boss
	boss.r = pose.mul({ 0, 0, 1, 0 }, boss.r)
	boss.p = { -boss.p[1], -boss.p[2], boss.p[3] }
	return data
end

return M
