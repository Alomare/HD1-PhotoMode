-- What a Helldiver wears and holds for a picture: any helmet, armor, cape and body the game or a mod has,
-- owned or not, any weapon in the hands, and the color sets of Warbonds & Cosmetics where that is
-- installed. On this machine only, and all of it goes back when Photo Mode closes.
--
-- The game draws a Helldiver from this machine's own copy of the look (the customization component's slave
-- state), and makes a part again when an index there changes. The look that is saved and sent to other
-- players is another table (the master state), which this never writes.
-- A weapon is a plain unit of the game linked to the hand, with the real one hidden.
local M = { api = nil, colors = nil, worn = {} }

M.SLOTS = {
	{ id = "helmet", label = "Helmet" }, { id = "body", label = "Armor" }, { id = "cape", label = "Cape" }, { id = "gender", label = "Body type" },
}
-- The parts a color set goes on, by Warbonds & Cosmetics' names for them.
M.PAINTED = { { id = "helmet", label = "Helmet colors" }, { id = "armor", label = "Armor colors" }, { id = "cape", label = "Cape colors" }, { id = "primary", label = "Weapon colors" } }

local function g(name) return rawget(_G, name) end

local function state_of(unit)
	local custom = M.api and M.api.game.slaves("customization")[unit]
	return type(custom) == "table" and type(custom.state) == "table" and custom.state or nil
end

local function record(unit)
	local r = M.worn[unit]
	if not r then
		r = { was = {}, now = {}, look = {} }
		M.worn[unit] = r
	end
	return r
end

-- Weapon models are loaded in a mission only, and the game stops on a unit that isn't loaded. The engine
-- can't be asked about one. Helmets, armor and capes are loaded on the ship too, for the armory.
local function has_weapons() return M.api ~= nil and M.api.game.in_mission() == true end

-- The unit a cosmetic is drawn with.
local function path_of(slot, entry, gender)
	if slot ~= "body" then return entry.unit_path end
	local genders = (g("CustomizationSettings") or {}).gender
	local name = genders and genders[gender or 1] and genders[gender or 1].name or "male"
	local side = entry[name] or entry.male
	return side and side.unit_path
end

-- Every item of a slot: { { id = the game's index, label }, ... }. An item with no model is left out, and
-- so is the tutorial's scarf, which is loaded in the tutorial only.
function M.list(slot, unit)
	local settings = (g("CustomizationSettings") or {})[slot]
	local state = unit and state_of(unit)
	local out = {}
	for i, entry in ipairs(settings or {}) do
		local path = path_of(slot, entry, state and state.gender)
		if slot == "gender" then
			out[#out + 1] = { id = i, label = entry.name == "female" and "Female" or "Male" }
		elseif path and path:sub(1, 9) ~= "tutorial/" then
			out[#out + 1] = { id = i, label = M.api.catalog.text(entry.name) }
		end
	end
	return out
end

function M.get(unit, slot)
	local state = unit and state_of(unit)
	return state and state[slot] or nil
end

function M.set(unit, slot, index)
	local state = unit and state_of(unit)
	local known = false
	for _, item in ipairs(state and M.list(slot, unit) or {}) do known = known or item.id == index end
	if not known then return false end
	local r = record(unit)
	if r.was[slot] == nil then r.was[slot] = state[slot] end
	r.now[slot] = index
	state[slot] = index
	return true
end

function M.default(unit, slot)
	local r = M.worn[unit]
	if r and r.was[slot] ~= nil then return r.was[slot] end
	return M.get(unit, slot)
end

-- ---- weapons --------------------------------------------------------------------------------------------

local function each_support(add)
	local lsm, settings = g("LuaSettingsManager"), g("LoadoutSettings")
	if not (lsm and settings) then return end
	for _, s in ipairs(settings.stratagems or {}) do
		local ok, crate = pcall(function() return s.unit and lsm:get_settings_by_unit_path(s.unit) end)
		local info = ok and crate and crate.supply_crate_info
		local weapon = false
		for _, sub in ipairs(s.stratagem_subtypes or {}) do weapon = weapon or sub == "weapon" end
		local pickup = weapon and info and info.content and info.content[1] and info.content[1].unit_path
		local got, path = pcall(function() return pickup and lsm:get_settings_path_by_unit_path(pickup) end)
		if got and path then add(s.name, path) end
	end
end

-- Every weapon the game has: { { id = unit path, label }, ... }. None outside a mission.
function M.weapons()
	local out, seen = {}, {}
	if not has_weapons() then return out end
	local function add(name, path)
		if path and not seen[path] then
			seen[path] = true
			out[#out + 1] = { id = path, label = M.api.catalog.text(name) }
		end
	end
	local L = g("LoadoutSettings") or {}
	for _, list in ipairs({ L.primary_weapon or {}, L.sidearm_weapon or {} }) do
		for _, e in ipairs(list) do
			local own = M.api.weapons and M.api.weapons.get and M.api.weapons.get(e.name)
			add(e.name, own and own.model or e.unit_path)
		end
	end
	each_support(add)
	return out
end

local function world_of()
	local st = M.api.game.state()
	local proxy = type(st) == "table" and st.world_proxy
	return proxy and proxy:get_world() or nil
end

local function drop(r)
	local w = r.weapon
	r.weapon = nil
	if not w then return end
	local U, world = g("Unit"), world_of()
	local ok, alive = pcall(U.alive, w.unit)
	if ok and alive and world then pcall(g("World").destroy_unit, world, w.unit) end
end

function M.weapon(unit)
	local r = M.worn[unit]
	return r and r.weapon and r.weapon.path or "own"
end

-- Puts a weapon in the right hand: "own" is the one really carried. Answers false when it can't.
-- shown: whether the real weapon shows once it's back.
function M.hold(unit, path, shown)
	local r = record(unit)
	drop(r)
	if path == "own" then
		pcall(M.api.world.part_visible, unit, "weapon", shown ~= false)
		return true
	end
	local U, world = g("Unit"), world_of()
	local known = false
	for _, w in ipairs(M.weapons()) do known = known or w.id == path end
	if not (world and known) then return false end
	local node = U.has_node(unit, "r_hand_attach") and U.node(unit, "r_hand_attach")
	if not node then return false end
	local ok, made = pcall(g("World").spawn_unit, world, path)
	if not ok or not made then return false end
	pcall(g("World").link_unit, world, made, 0, unit, node)
	pcall(M.api.world.part_visible, unit, "weapon", false)
	r.weapon = { path = path, unit = made }
	M.paint(unit)
	return true
end

-- ---- color sets -----------------------------------------------------------------------------------------

-- Color sets come from Warbonds & Cosmetics (alomare.warbondscosmetics), through three of its exports:
--   color_sets.list()                          { { id, name, ... }, ... }
--   color_sets.preview(unit, look)             a Helldiver's colors on this machine only, nothing saved or
--     sent: look = { helmet = "<id>", armor = false, ... }. false is the item's own colors, a slot left out
--     stays as worn, and no look ends the preview.
--   color_sets.preview_item(item, unit, slot)  optional: a unit linked to a Helldiver, painted as that slot.
function M.find_colors()
	M.colors = nil
	local ok, lib = pcall(obsidian.import, "alomare.warbondscosmetics")
	local sets = ok and type(lib) == "table" and lib.color_sets
	if type(sets) == "table" and type(sets.list) == "function" and type(sets.preview) == "function" then M.colors = sets end
	return M.colors ~= nil
end

-- "worn", "none" for the item's own colors, then every color set.
function M.color_choices()
	local out = { { id = "worn", label = "As worn" }, { id = "none", label = "None" } }
	local ok, list = pcall(M.colors.list)
	for _, s in ipairs(ok and type(list) == "table" and list or {}) do
		local name = type(s.name) == "table" and (s.name.en or select(2, next(s.name))) or s.name
		out[#out + 1] = { id = "set:" .. tostring(s.id), label = tostring(name or s.id) }
	end
	return out
end

function M.paint(unit)
	local r = M.worn[unit]
	if not (r and M.colors) then return end
	local look = nil
	for slot, v in pairs(r.look) do
		look = look or {}
		look[slot] = v ~= "none" and v:match("^set:(.*)$") or false
	end
	local ok, err = pcall(M.colors.preview, unit, look)
	if not ok then obsidian.log("photo mode: color sets: " .. tostring(err)) end
	if r.weapon and type(M.colors.preview_item) == "function" then pcall(M.colors.preview_item, r.weapon.unit, unit, "primary") end
end

function M.color(unit, slot)
	local r = M.worn[unit]
	return r and r.look[slot] or "worn"
end

function M.set_color(unit, slot, id)
	record(unit).look[slot] = id ~= "worn" and id or nil
	M.paint(unit)
end

-- ---- back -----------------------------------------------------------------------------------------------

-- Once a frame: the game writes its own look over this one when it hears of a change.
function M.tick()
	for unit, r in pairs(M.worn) do
		local ok, alive = pcall(g("Unit").alive, unit)
		if not (ok and alive) then
			drop(r)
			M.worn[unit] = nil
		elseif next(r.now) then
			local state = state_of(unit)
			for slot, index in pairs(state and r.now or {}) do
				if state[slot] ~= index then state[slot] = index end
			end
		end
	end
end

function M.changed(unit)
	local function any(r)
		if r.weapon or next(r.look) then return true end
		for slot, index in pairs(r.now) do if r.was[slot] ~= index then return true end end
		return false
	end
	if unit then return M.worn[unit] ~= nil and any(M.worn[unit]) end
	for _, r in pairs(M.worn) do if any(r) then return true end end
	return false
end

-- A Helldiver back in what it really wears: the look the game keeps for it, or the one it had here.
function M.restore(unit, weapon_shown)
	local r = M.worn[unit]
	if not r then return end
	M.worn[unit] = nil
	local ok, alive = pcall(g("Unit").alive, unit)
	if r.weapon then
		drop(r)
		if ok and alive then pcall(M.api.world.part_visible, unit, "weapon", weapon_shown ~= false) end
	end
	if not (ok and alive) then return end
	local state = state_of(unit)
	local got, master = pcall(M.api.game.master, unit, "customization")
	for slot, was in pairs(r.was) do
		local real = got and type(master) == "table" and master[slot]
		if state then state[slot] = type(real) == "number" and real or was end
	end
	if M.colors and next(r.look) then pcall(M.colors.preview, unit, nil) end
end

function M.stop()
	for unit in pairs(M.worn) do pcall(M.restore, unit) end
	M.worn = {}
end

return M
