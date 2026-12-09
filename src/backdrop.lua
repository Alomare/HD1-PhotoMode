-- A solid colour behind the Helldiver, for pictures cut out later: every unit of the level hidden but
-- the player's Helldiver and what it carries, the particles that follow the camera taken away, and a
-- sphere of one colour around the camera. The sphere is the sky dome (src/sky.lua) in a flat colour,
-- twice: upright, and turned over under it, as the dome is only a half. Built by tools/build_sky.py and
-- loaded with the Fix skies option, as the skies are.
--
-- Units are hidden mesh by mesh, and only the meshes that showed, so the meshes the game keeps hidden
-- (such as the stratagem radio) stay hidden when the level comes back. A unit with no meshes hides
-- whole. New units (shells, drops) are hidden as they come, once a second.
local sky = obsidian.module("src/sky")

local M = {
	color = nil,    -- the colour shown, or nil while the level shows
	domes = {},     -- the two halves, as api.world.prop answers them
	hidden = {},    -- unit -> list of the mesh indices hidden, or true for a unit hidden whole
	seen = {},      -- unit -> true once looked at
	scan_in = 0,
	brightness = nil,
	taken = {},     -- camera particle id -> true, for the ones to bring back
	paths = {},     -- camera particle id -> { path, pc }, as the game added them
}

-- brightness: the dome's "intensity" at an exposure of 1. The engine multiplies the picture by the
-- exposure, so the intensity is divided by it. The tone curve after that is the planet's, and differs
-- from mission to mission (measured 2026-12-09: green read 251 at 1 on one, 161 on another). Far past
-- the top of every curve a full channel reads 255 and an empty one 0 (from 20 on; 40 leaves room), so
-- the pure colours are exact everywhere. Grey sits on the curve: 1.2 read 129 where 1 read 118, and
-- reads lighter on missions with a steeper curve.
M.COLORS = {
	{ id = "green", label = "Green", swatch = { 0, 255, 0 } },
	{ id = "blue", label = "Blue", swatch = { 0, 0, 255 } },
	{ id = "magenta", label = "Magenta", swatch = { 255, 0, 255 } },
	{ id = "white", label = "White", swatch = { 255, 255, 255 } },
	{ id = "grey", label = "Grey", swatch = { 128, 128, 128 }, brightness = 1.2 },
	{ id = "black", label = "Black", swatch = { 0, 0, 0 } },
}
M.DEFAULT = "green"
M.RADIUS = 1800
M.MADE_RADIUS = 500
M.SCAN = 1         -- seconds between looks for new units
M.BRIGHTNESS = 40  -- for the colours with no brightness of their own

local function g(name) return rawget(_G, name) end

function M.available() return sky.available() end

function M.unit_of(id) return "photomode/backdrop/" .. id end

local function color_of(id)
	for _, c in ipairs(M.COLORS) do
		if c.id == id then return c end
	end
	return nil
end

function M.known(id) return color_of(id) ~= nil end

-- How far the camera has to see for the sphere.
function M.far() return M.RADIUS + 600 end

-- The intensity of a colour at an exposure.
function M.intensity_for(id, exposure)
	local c = color_of(id)
	return (c and c.brightness or M.BRIGHTNESS) / math.max(0.05, exposure or 1)
end

-- Shading that would change the colour on screen, by api.world.shading name: off while the backdrop
-- shows, whatever the panel says. bloom_y: the planet's second bloom value, kept. exposure: the one the
-- intensity was worked out for, sent too, as the planet's can't always be read. Bloom's threshold sits
-- far above the dome's brightness, or the dome would glow over the Helldiver's edges.
function M.forced(bloom_y, exposure)
	return {
		exposure = { "scalar", exposure or 1.5 },
		-- The dome is a lit-by-itself material, which each planet's shading can scale.
		emissive_material_intensity = { "scalar", 1 },
		vignette_opacity = { "scalar", 0 },
		bloom_threshold_offset = { "vector2", { 1000, bloom_y or 0.385 } },
		fog_depth_range = { "vector2", { 5000, 5001 } },
		color_grading_enabled = { "scalar", 0 },
		dust_opacity = { "scalar", 0 },
		dof_amount = { "scalar", 0 },
	}
end

local function world_of(api)
	local st = api.game.state()
	local proxy = type(st) == "table" and st.world_proxy
	return proxy and proxy:get_world() or nil
end

-- What stays: the player's Helldiver, the units linked to it, the cape and the sphere.
function M.keep_set(api)
	local keep = {}
	local me = api.game.my_unit()
	if me then
		keep[me] = true
		for _, u in ipairs(api.world.parts_of(me) or {}) do keep[u] = true end
		local cape = api.world.cape_of and api.world.cape_of(me)
		if cape then keep[cape] = true end
	end
	for _, d in ipairs(M.domes) do
		if d.unit then keep[d.unit] = true end
	end
	return keep
end

local function hide_unit(u)
	local U = g("Unit")
	local ok, n = pcall(U.num_meshes, u)
	if not ok then return end
	if n == 0 then
		if pcall(U.set_unit_visibility, u, false) then M.hidden[u] = true end
		return
	end
	local list = {}
	for i = 0, n - 1 do
		local got, shown = pcall(U.mesh_visibility, u, i)
		if got and shown and pcall(U.set_mesh_visibility, u, i, false) then list[#list + 1] = i end
	end
	if #list > 0 then M.hidden[u] = list end
end

local function show_unit(u, list)
	local U = g("Unit")
	local ok, alive = pcall(U.alive, u)
	if not (ok and alive) then return end
	if list == true then
		pcall(U.set_unit_visibility, u, true)
	else
		for _, i in ipairs(list) do pcall(U.set_mesh_visibility, u, i, true) end
	end
end

-- Hides the units not looked at yet, and shows again a hidden unit that is now kept (a weapon picked up).
-- Answers how many units were hidden this time.
function M.scan(api)
	local w, W = world_of(api), g("World")
	if not (w and W and g("Unit")) then return 0 end
	local ok, units = pcall(W.units, w)
	if not ok or type(units) ~= "table" then return 0 end
	local keep = M.keep_set(api)
	local count = 0
	for _, u in ipairs(units) do
		if not M.seen[u] then
			M.seen[u] = true
			if not keep[u] then
				hide_unit(u)
				if M.hidden[u] then count = count + 1 end
			end
		end
	end
	for u, list in pairs(M.hidden) do
		if keep[u] then
			show_unit(u, list)
			M.hidden[u] = nil
		end
	end
	return count
end

-- The particles the game links to its camera (wind, embers, leaves): CameraManager.camera_particles,
-- id -> particles. They're taken away and added again by id, with the path the game added them with.
local function camera_manager() return g("CameraManager") end

function M.take_particles(api)
	local cm = camera_manager()
	local list = type(cm) == "table" and cm.camera_particles
	if type(list) ~= "table" then return 0 end
	local w, W = world_of(api), g("World")
	local count = 0
	for id, particles in pairs(list) do
		list[id] = nil
		if w and W then pcall(W.destroy_particles, w, particles) end
		M.taken[id] = true
		count = count + 1
	end
	return count
end

function M.give_particles()
	local cm = camera_manager()
	for id in pairs(M.taken) do
		local p = M.paths[id]
		if p and type(cm) == "table" and type(cm.add_camera_particle) == "function" then pcall(cm.add_camera_particle, cm, id, p[1], p[2]) end
	end
	M.taken = {}
end

-- Hooks of CameraManager (main.lua). The game adds a particle as the camera enters an area of the
-- level: while the backdrop shows, it waits until the backdrop goes.
function M.on_add_particle(original, self, id, path, pc)
	if id ~= nil then M.paths[id] = { path, pc } end
	if M.color then
		M.taken[id] = true
		return
	end
	return original(self, id, path, pc)
end

function M.on_remove_particle(original, self, id)
	if M.color then M.taken[id] = nil end
	return original(self, id)
end

local function set_intensity(value)
	local U, Mesh, Mat = g("Unit"), g("Mesh"), g("Material")
	for _, d in ipairs(M.domes) do
		pcall(function()
			for i = 0, U.num_meshes(d.unit) - 1 do
				local mesh = U.mesh(d.unit, i)
				for j = 0, Mesh.num_materials(mesh) - 1 do Mat.set_scalar(Mesh.material(mesh, j), "intensity", value) end
			end
		end)
	end
end

local function remove_domes()
	for _, d in ipairs(M.domes) do pcall(d.remove, d) end
	M.domes, M.brightness = {}, nil
end

-- The two halves of the sphere in a colour, around pos.
local function spawn(api, id, pos)
	local at = { x = pos.x, y = pos.y, z = pos.z }
	local up, why = api.world.prop(M.unit_of(id), at, { scale = M.RADIUS / M.MADE_RADIUS })
	if not up then return false, why end
	M.domes = { up }
	local down = api.world.prop(M.unit_of(id), at, { scale = M.RADIUS / M.MADE_RADIUS })
	if down then
		M.domes[2] = down
		local Q, V3 = g("Quaternion"), g("Vector3")
		pcall(function() g("Unit").set_local_rotation(down.unit, 0, Q.axis_angle(V3(1, 0, 0), math.pi)) end)
	end
	return true
end

-- Shows the colour around pos, the camera's position. exposure: the one on screen. Answers true, or
-- false and why not.
function M.show(api, id, pos, exposure)
	if not M.available() then return false, "off" end
	if not M.known(id) then return false, "unknown" end
	if M.color ~= id then
		remove_domes()
		local ok, why = spawn(api, id, pos)
		if not ok then return false, why end
		if not M.color then
			M.seen, M.scan_in = {}, 0
			M.take_particles(api)
		end
		M.color = id
	end
	for _, d in ipairs(M.domes) do
		if d.alive and d:alive() then d:move({ x = pos.x, y = pos.y, z = pos.z }) end
	end
	local value = M.intensity_for(id, exposure)
	if M.brightness == nil or math.abs(M.brightness - value) > 1e-4 then
		set_intensity(value)
		M.brightness = value
	end
	return true
end

-- Once a frame while the backdrop shows.
function M.tick(api, dt)
	if not M.color then return end
	M.scan_in = M.scan_in - (dt or 0)
	if M.scan_in > 0 then return end
	M.scan_in = M.SCAN
	M.scan(api)
end

-- The level back as it was.
function M.hide()
	if not M.color and #M.domes == 0 then return end
	for u, list in pairs(M.hidden) do show_unit(u, list) end
	M.hidden, M.seen = {}, {}
	remove_domes()
	M.color = nil
	M.give_particles()
end

return M
