-- What a Helldiver wears for a picture (src/wardrobe.lua), against a stand-in for the game's tables.
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

local function setup()
	local me = { name = "me" }
	local slave = { helmet = 1, body = 1, cape = 1, gender = 1 }
	local master = { helmet = 1, body = 1, cape = 1, gender = 1 }
	local rec = { parts = {}, spawned = {}, destroyed = 0 }
	rawset(_G, "CustomizationSettings", {
		helmet = { { name = "a", unit_path = "h/a" }, { name = "b", unit_path = "h/b" }, { name = "gone" } },
		body = { { name = "x", male = { unit_path = "b/xm" }, female = { unit_path = "b/xf" } }, { name = "y", male = { unit_path = "b/ym" }, female = { unit_path = "b/yf" } } },
		cape = { { name = "c", unit_path = "c/c" }, { name = "scarf", unit_path = "tutorial/unit/scarf" } }, gender = { { name = "male" }, { name = "female" } },
	})
	rawset(_G, "LoadoutSettings", { primary_weapon = { { name = "rifle", unit_path = "w/rifle" }, { name = "paid", unit_path = "w/paid" } }, sidearm_weapon = { { name = "pistol", unit_path = "w/pistol" } }, stratagems = {} })
	rawset(_G, "LuaSettingsManager", {})
	rawset(_G, "Application", { resolution = function() return 1920, 1080 end })
	rawset(_G, "Unit", { alive = function(u) return not u.dead end, has_node = function() return true end, node = function() return 5 end })
	rawset(_G, "World", { spawn_unit = function(_, path) local u = { path = path } rec.spawned[#rec.spawned + 1] = u return u end,
		link_unit = function(_, u, _, parent, node) u.parent, u.node = parent, node end, destroy_unit = function(_, u) u.dead = true rec.destroyed = rec.destroyed + 1 end })
	local api = {
		game = { in_mission = function() return not rec.ship end, slaves = function() return { [me] = { state = slave } } end, master = function() return master end,
			state = function() return { world_proxy = { get_world = function() return "world" end } } end },
		catalog = { text = function(k) return k:upper() end },
		world = { part_visible = function(_, part, on) rec.parts[part] = on return true end },
	}
	local wardrobe = obsidian.module("src/wardrobe")
	wardrobe.api = api
	return wardrobe, me, slave, master, rec
end

test("the ship has no weapon models loaded, so none is offered or spawned there", function()
	local w, me, _, _, rec = setup()
	rec.ship = true
	eq(#w.weapons(), 0)
	eq(w.hold(me, "w/rifle", true), false)
	eq(#rec.spawned, 0)
	eq(#w.list("helmet", me) > 0, true)
end)

test("the tutorial's scarf is left out: its model is loaded in the tutorial only", function()
	local w, me = setup()
	eq(#w.list("cape", me), 1)
	eq(w.set(me, "cape", 2), false, "nor put on some other way")
end)

test("every item shows, owned or not", function()
	local w, me = setup()
	local list = w.list("helmet", me)
	eq(#list, 2)
	eq(list[2].id, 2) eq(list[2].label, "B")
	eq(#w.weapons(), 3, "paid weapons too")
end)

test("a change writes this machine's look alone, and goes back to the game's", function()
	local w, me, slave, master = setup()
	eq(w.set(me, "helmet", 2), true)
	eq(slave.helmet, 2, "seen here") eq(master.helmet, 1, "never saved or sent")
	eq(w.changed(me), true)
	eq(w.default(me, "helmet"), 1, "the reset button's value")
	slave.helmet = 1 -- the game hears of a change and writes its own again
	w.tick()
	eq(slave.helmet, 2, "held")
	master.helmet = 3
	w.stop()
	eq(slave.helmet, 3, "what the game has for it now")
	eq(slave.body, 1, "the rest untouched")
	eq(w.changed(), false)
end)

test("a weapon goes in the hand over the real one, and leaves nothing behind", function()
	local w, me, _, _, rec = setup()
	eq(w.hold(me, "w/rifle"), true)
	eq(rec.spawned[1].parent, me) eq(rec.parts.weapon, false, "the real one hides")
	w.hold(me, "w/pistol")
	eq(rec.destroyed, 1, "one at a time")
	eq(w.weapon(me), "w/pistol")
	w.stop()
	eq(rec.destroyed, 2) eq(rec.parts.weapon, true, "the real one is back")
	eq(w.hold(me, "h/missing"), false, "a model that isn't there")
end)

test("color sets are previewed through the library, and hidden without it", function()
	local w, me = setup()
	obsidian.import = function() return nil end
	eq(w.find_colors(), false)
	eq(w.colors, nil)
	obsidian.import = function() return { color_sets = { list = function() return {} end } } end
	eq(w.find_colors(), false, "a library without the preview")
	local looks = {}
	obsidian.import = function() return { color_sets = { list = function() return { { id = "sand", name = "Sand" } } end, preview = function(_, look) looks[#looks + 1] = look or "end" end } } end
	eq(w.find_colors(), true)
	eq(w.color_choices()[3].label, "Sand")
	w.set_color(me, "helmet", "set:sand")
	eq(looks[1].helmet, "sand")
	w.set_color(me, "cape", "none")
	eq(looks[2].cape, false, "the item's look")
	eq(looks[2].armor, nil, "as worn")
	w.stop()
	eq(looks[#looks], "end")
end)

return T
