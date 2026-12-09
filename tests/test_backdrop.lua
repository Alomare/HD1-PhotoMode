-- The solid backdrop against a stand-in world: which units hide, what comes back, the camera's particles.
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

-- Units are tables { name, meshes = { [0] = shown, ... } }, or { name, whole = true } with no meshes.
local function world(units)
	local w = { units = units, destroyed = {}, visible = {} }
	rawset(_G, "World", {
		units = function() return w.units end,
		destroy_particles = function(_, p) w.destroyed[#w.destroyed + 1] = p end,
	})
	rawset(_G, "Unit", {
		alive = function(u) return not u.gone end,
		num_meshes = function(u) return u.meshes and (#u.meshes + 1) or 0 end,
		mesh_visibility = function(u, i) return u.meshes[i] end,
		set_mesh_visibility = function(u, i, on) u.meshes[i] = on end,
		set_unit_visibility = function(u, on) u.shown = on end,
		mesh = function() return "mesh" end,
		set_local_rotation = function(u, _, q) u.rotation = q end,
	})
	rawset(_G, "Mesh", { num_materials = function() return 1 end, material = function() return "material" end })
	rawset(_G, "Material", { set_scalar = function(_, k, v) w[k] = v end })
	rawset(_G, "Quaternion", { axis_angle = function(_, a) return "turned " .. a end })
	rawset(_G, "Vector3", function(x, y, z) return { x = x, y = y, z = z } end)
	return w
end

local function api_for(me, parts)
	local props = {}
	local api = {
		props = props,
		game = { my_unit = function() return me end, state = function() return { world_proxy = { get_world = function() return "world" end } } end },
		world = {
			parts_of = function() return parts or {} end,
			cape_of = function() return nil end,
			prop = function(name, at, opts)
				local p = { name = name, unit = { name = name, meshes = { [0] = true } }, at = at, scale = opts and opts.scale }
				function p:alive() return not self.removed end
				function p:move(pos) self.at = pos end
				function p:remove() self.removed = true end
				props[#props + 1] = p
				return p
			end,
		},
	}
	return api
end

test("everything_but_the_helldiver_hides_and_only_what_was_shown_comes_back", function()
	local me = { name = "me", meshes = { [0] = true } }
	local gun = { name = "gun", meshes = { [0] = true } }
	local rock = { name = "rock", meshes = { [0] = true, [1] = false, [2] = true } }
	local ground = { name = "ground", whole = true }
	local w = world({ me, gun, rock, ground })
	local api = api_for(me, { gun })
	local backdrop = obsidian.module("src/backdrop")
	eq(backdrop.show(api, "green", { x = 1, y = 2, z = 3 }, 1), true)
	backdrop.tick(api, 0.016)
	eq(me.meshes[0], true, "the Helldiver shows")
	eq(gun.meshes[0], true, "and what it carries")
	eq(rock.meshes[0] or rock.meshes[2], false, "the level hides")
	eq(ground.shown, false, "a unit with no meshes hides whole")
	eq(api.props[1].name, "photomode/backdrop/green")
	eq(#api.props, 2, "two halves of a sphere")
	eq(api.props[2].unit.rotation, "turned " .. math.pi, "the second turned over")
	near(api.props[1].scale, 1800 / 500, "as large as the sky")
	backdrop.hide()
	eq(rock.meshes[0] and rock.meshes[2], true, "the level shows again")
	eq(rock.meshes[1], false, "a mesh the game hid stays hidden")
	eq(ground.shown, true)
	eq(api.props[1].removed and api.props[2].removed, true, "the sphere goes")
	eq(backdrop.color, nil)
end)

test("new_units_hide_once_a_second_and_kept_ones_come_back", function()
	local me = { name = "me", meshes = { [0] = true } }
	local w = world({ me })
	local parts = {}
	local api = api_for(me, parts)
	local backdrop = obsidian.module("src/backdrop")
	backdrop.show(api, "blue", { x = 0, y = 0, z = 0 }, 1)
	backdrop.tick(api, 0.016)
	local shell = { name = "shell", meshes = { [0] = true } }
	w.units[#w.units + 1] = shell
	backdrop.tick(api, 0.5)
	eq(shell.meshes[0], true, "not yet")
	backdrop.tick(api, 0.6)
	eq(shell.meshes[0], false, "hidden at the next look")
	parts[1] = shell
	backdrop.tick(api, 1.1)
	eq(shell.meshes[0], true, "picked up, so it shows")
	backdrop.hide()
end)

test("the_camera_particles_go_and_come_back_by_path", function()
	local me = { name = "me", meshes = { [0] = true } }
	local w = world({ me })
	local api = api_for(me)
	local backdrop = obsidian.module("src/backdrop")
	local added = {}
	local cm = { camera_particles = {} }
	function cm:add_camera_particle(id, path) added[#added + 1] = { id, path } self.camera_particles[id] = "fx " .. path end
	function cm:remove_camera_particle(id) self.camera_particles[id] = nil end
	rawset(_G, "CameraManager", cm)
	local function add(id, path) return backdrop.on_add_particle(cm.add_camera_particle, cm, id, path) end
	add("wind", "camera_desert_wind")
	eq(cm.camera_particles.wind, "fx camera_desert_wind")
	backdrop.show(api, "green", { x = 0, y = 0, z = 0 }, 1)
	eq(cm.camera_particles.wind, nil, "taken away")
	eq(w.destroyed[1], "fx camera_desert_wind")
	add("leaves", "camera_leaves")
	eq(cm.camera_particles.leaves, nil, "one added meanwhile waits")
	backdrop.hide()
	eq(cm.camera_particles.wind, "fx camera_desert_wind", "back")
	eq(cm.camera_particles.leaves, "fx camera_leaves", "and the one that waited")
	rawset(_G, "CameraManager", nil)
end)

test("the_brightness_follows_the_exposure", function()
	local me = { name = "me", meshes = { [0] = true } }
	local w = world({ me })
	local api = api_for(me)
	local backdrop = obsidian.module("src/backdrop")
	backdrop.show(api, "white", { x = 0, y = 0, z = 0 }, 2)
	near(w.intensity, backdrop.BRIGHTNESS / 2, "halved at exposure 2")
	backdrop.show(api, "white", { x = 5, y = 0, z = 0 }, 1)
	near(w.intensity, backdrop.BRIGHTNESS)
	eq(api.props[1].at.x, 5, "the sphere follows the camera")
	backdrop.show(api, "grey", { x = 5, y = 0, z = 0 }, 1)
	near(w.intensity, 1.2, "grey on the curve, not past the top")
	eq(backdrop.BRIGHTNESS >= 20, true, "the pure colors past the top of every curve")
	eq(backdrop.show(api, "purple", { x = 0, y = 0, z = 0 }, 1), false, "only the colors built")
	backdrop.hide()
end)

test("without_fix_skies_nothing_spawns", function()
	OPTIONS.fix_sky = false
	local me = { name = "me", meshes = { [0] = true } }
	world({ me })
	local api = api_for(me)
	local backdrop = obsidian.module("src/backdrop")
	local ok, why = backdrop.show(api, "green", { x = 0, y = 0, z = 0 }, 1)
	eq(ok, false)
	eq(why, "off")
	eq(#api.props, 0, "no unit the game hasn't loaded")
end)

test("the_shading_that_changes_the_color_is_forced_off", function()
	local look = obsidian.module("src/look")
	look.set("vignette", 0.8)
	look.forced = obsidian.module("src/backdrop").forced(0.4, 2.5)
	local want = look.wanted()
	eq(want.exposure[2], 2.5, "the exposure the brightness was worked out for")
	eq(want.vignette_opacity[2], 0, "over the player's value")
	eq(want.color_grading_enabled[2], 0)
	eq(want.bloom_threshold_offset[2][2], 0.4, "the planet's second bloom value kept")
	eq(want.dof_amount[2], 0)
	eq(want.bloom_threshold_offset[2][1] > obsidian.module("src/backdrop").BRIGHTNESS, true, "no glow from the dome")
	eq(want.emissive_material_intensity[2], 1)
end)

return T
