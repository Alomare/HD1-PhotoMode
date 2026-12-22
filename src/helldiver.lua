-- The Helldiver for a picture: the game's own animations as poses, and the parts shown. Seen on this
-- machine only, and all of it goes back when Photo Mode closes. Posing by hand, the size and the place are
-- in src/poser.lua.
--
-- A pose here is one of the game's animation events for a Helldiver (api.world.pose, which ends the one
-- before it). A stopped world doesn't play animations, so the game runs for a moment (Pose time) to
-- blend it in, then stops again. Parts hide one by one through api.world.part_visible.
local M = { unit = nil, settle = 0, api = nil, posed = {} }

M.DEFAULTS = { pose_time = 0.6 }

-- The parts that hide on their own, and their names in api.world.HELLDIVER_PARTS.
M.PARTS = {
	{ id = "helmet", label = "Helmet", part = "helmet" },
	{ id = "armour", label = "Heavy armor", part = "heavy_armor" },
	{ id = "boots", label = "Boots", part = "boots" },
	{ id = "weapon", label = "Weapon in hand", part = "weapon" },
	{ id = "holstered", label = "Other weapons", part = "holstered" },
	{ id = "pack", label = "Backpack", part = "backpack" },
}
M.state = {}

-- Animation events the game's scripts and its animation list have for a Helldiver
-- (lua/generated/animation_events.lua). A unit without one leaves it out of the list.
M.POSES = {
	{ id = "game", label = "As it was" },
	{ id = "idle", label = "Standing", event = "idle" },
	{ id = "salute", label = "Salute", event = "salute" },
	{ id = "at_ease", label = "At ease", event = "at_ease" },
	{ id = "aim", label = "Aiming", event = "aim" },
	{ id = "aim_hip", label = "Hip fire", event = "aim_hip" },
	{ id = "stratagem", label = "Stratagem input", event = "on_enter_stratagem_input" },
	{ id = "grenade", label = "Grenade", event = "grenade_pull" },
	{ id = "radio", label = "Radio", event = "radio_activate" },
	{ id = "map", label = "Map", event = "map_open" },
	{ id = "yes", label = "Signal: yes", event = "com_yes" },
	{ id = "no", label = "Signal: no", event = "com_no" },
	{ id = "move", label = "Signal: move", event = "com_move" },
	{ id = "stay", label = "Signal: hold", event = "com_stay" },
	{ id = "sit", label = "Sitting", event = "sit" },
	{ id = "dive", label = "Dive", event = "dive" },
	{ id = "downed", label = "Downed", event = "get_downed" },
	{ id = "knocked", label = "Knocked down", event = "knockback_down" },
	{ id = "landing", label = "Landing", event = "intro_land" },
}

local function g(name) return rawget(_G, name) end

function M.reset()
	M.state = {}
	for k, v in pairs(M.DEFAULTS) do M.state[k] = v end
end
M.reset()

function M.get(k) return M.state[k] end

function M.set(k, v) M.state[k] = v end

local function part_of(id)
	for _, p in ipairs(M.PARTS) do
		if p.id == id then return p.part end
	end
	return nil
end

-- The units of a part on the Helldiver.
function M.part_units(api, unit, id)
	local part = part_of(id)
	if not (part and unit and api.world.part_units) then return {} end
	return api.world.part_units(unit, part)
end

-- Shows or hides a part. Answers false when the Helldiver has none of it.
function M.set_part(api, id, on)
	local part = part_of(id)
	if not (part and M.unit) then return false end
	M.state["show_" .. id] = on ~= false
	return api.world.part_visible(M.unit, part, on ~= false) == true
end

function M.part_shown(id) return M.state["show_" .. id] ~= false end

-- Every hidden part back.
function M.show_parts(api)
	for _, p in ipairs(M.PARTS) do
		if M.state["show_" .. p.id] == false and M.unit then pcall(api.world.part_visible, M.unit, p.part, true) end
		M.state["show_" .. p.id] = nil
	end
end

-- The poses this unit has.
function M.poses(unit)
	local U = g("Unit")
	local out = {}
	for _, p in ipairs(M.POSES) do
		local keep = true
		if p.event and unit and U and type(U.has_animation_event) == "function" then
			local ok, has = pcall(U.has_animation_event, unit, p.event)
			keep = not ok or has == true
		end
		if keep then out[#out + 1] = p end
	end
	return out
end

-- unit: the player's avatar.
function M.begin(unit, api)
	M.reset()
	M.unit, M.settle, M.api, M.posed = unit, 0, api, {}
	return unit ~= nil
end

-- The animation a Helldiver was given, "game" for none.
function M.pose_of(unit) return unit and M.posed[unit] or "game" end

-- Sends a pose's animation event to a Helldiver, the player's when left out, after ending the one before.
-- Answers true when it went, false and why not.
function M.pose(id, unit)
	unit = unit or M.unit
	local api = M.api
	if not (unit and api) then return false, "no_helldiver" end
	for _, p in ipairs(M.POSES) do
		if p.id == id then
			if not p.event then
				M.posed[unit] = nil
				if api.world.end_pose(unit) then M.settle = M.state.pose_time end
				return true
			end
			local ok = api.world.pose(unit, p.event)
			if not ok then return false, "no_event" end
			M.posed[unit] = id
			M.settle = M.state.pose_time
			return true
		end
	end
	return false, "unknown"
end

-- Every Helldiver out of the pose it was given, and every part shown.
function M.restore(api)
	M.show_parts(api)
	for unit in pairs(M.posed) do
		local ok, alive = pcall(g("Unit").alive, unit)
		if ok and alive then pcall(api.world.end_pose, unit) end
	end
	M.unit, M.settle, M.posed = nil, 0, {}
	M.reset()
end

return M
