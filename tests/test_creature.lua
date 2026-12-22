-- Posing a character that isn't a Helldiver (src/creature.lua), on a stand-in with a body, a tail and four legs.
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end
local engine = dofile("tests/engine.lua")

local function gap(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) end

-- 0 root, 1 a mesh on the root, 2 the body, 3 a fork, then legs of three bones, a marker on a foot and a tail.
local function bug()
	local unit = { alive = true, nodes = {}, up = {} }
	local function add(up, x, y, z)
		local i = unit.nodes[0] and #unit.nodes + 1 or 0
		unit.nodes[i] = { p = { x, y, z }, r = { 0, 0, 0, 1 }, s = { 1, 1, 1 } }
		unit.up[i] = up
		return i
	end
	add(nil, 5, 0, 0)
	add(0, 0, 0, 0)
	local body = add(0, 0, 0, 1)
	local fork = add(body, 0, 0.2, 0)
	unit.feet, unit.knees = {}, {}
	for i, s in ipairs({ { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }) do
		local hip = add(fork, 0.2 * s[1], 0.2 * s[2], 0)
		unit.knees[i] = add(hip, 0.4 * s[1], 0, 0.3)
		unit.feet[i] = add(unit.knees[i], 0.2 * s[1], 0, -0.9)
		add(unit.feet[i], 0, 0, 0.001)
	end
	unit.tail = add(body, 0, -0.8, 0)
	return unit
end

local function setup()
	local pose, me = engine()
	local poser, unit = obsidian.module("src/poser"), bug()
	poser.set_subjects({ { unit = me, name = "Player" }, { unit = unit, name = "Bug", creature = true } })
	return poser, pose, unit, me
end

local function place(pose, unit, i) return (pose.world_in_test(unit, i)) end

local function drag(poser, pose, id, by)
	local s = poser.current
	poser.select(id)
	local n = poser.selected()
	local from = poser.start_of(s, n)
	local target = pose.add(poser.place_of(s, n), by)
	poser.note()
	poser.move(s, n, from, target)
	pose.apply()
	return target
end

test("the joints are found and what sits on them is left out", function()
	local poser, _, unit = setup()
	local rig = obsidian.module("src/creature").rig(unit)
	eq(rig.nodes[1].kind, "place")
	eq(rig.nodes[2].kind, "body")
	eq(rig.by_id["#1"], nil, "a mesh")
	eq(rig.by_id["#" .. (unit.feet[1] + 1)], nil, "a marker")
	local foot = rig.by_id["#" .. unit.feet[1]]
	eq(foot.kind, "strip")
	eq(#foot.chain, 3, "from the hip")
	eq(rig.nodes[3].last, true, "ends first")
	eq(obsidian.module("src/creature").rig({ alive = true, up = {}, nodes = { [0] = unit.nodes[0], { p = { 0, 0, 0 }, r = { 0, 0, 0, 1 }, s = { 1, 1, 1 } } } }), nil, "nothing to pose")
end)

test("a dragged foot goes to the mouse, the leg keeps its lengths and the rest stays", function()
	local poser, pose, unit = setup()
	eq(poser.pick(unit), true)
	local other = place(pose, unit, unit.feet[2])
	local long = gap(place(pose, unit, unit.knees[1]), place(pose, unit, unit.feet[1]))
	local target = drag(poser, pose, "#" .. unit.feet[1], { 0.1, 0.2, 0.3 })
	near(gap(place(pose, unit, unit.feet[1]), target), 0, "at the target", 0.02)
	near(gap(place(pose, unit, unit.knees[1]), place(pose, unit, unit.feet[1])), long, "shin", 1e-6)
	near(gap(place(pose, unit, unit.feet[2]), other), 0, "another foot", 1e-6)
	poser.undo()
	pose.apply()
	eq(poser.edited(), false, "undone")
	near(place(pose, unit, unit.feet[1])[3], 0.4, "back", 1e-6)
end)

test("the body moves, the rings turn it, and the place and size work", function()
	local poser, pose, unit = setup()
	poser.pick(unit)
	drag(poser, pose, "#2", { 0, 0, -0.4 })
	near(place(pose, unit, 2)[3], 0.6, "lower", 1e-6)
	poser.set_value(poser.selected(), 1, 25)
	pose.apply()
	near(poser.values(poser.selected())[1], 25, "turned", 1e-3)
	near(place(pose, unit, 2)[3], 0.6, "still lower", 1e-6)
	drag(poser, pose, "place", { 1, 0, 0 })
	near(place(pose, unit, 0)[1], 6, "moved", 1e-6)
	poser.set_root("size", 2)
	pose.apply()
	near(place(pose, unit, 2)[3], 1.2, "twice the size", 1e-6)
	poser.reset_all()
	pose.apply()
	near(place(pose, unit, 0)[1], 5, "back", 1e-6)
	near(place(pose, unit, 2)[3], 1, "as it was", 1e-6)
end)

test("what only a Helldiver has does nothing to a creature", function()
	local poser, pose, unit, me = setup()
	poser.pick(unit)
	eq(poser.person.unit, me, "the Helldiver to dress stays")
	poser.set_hand("l_", "fist")
	poser.set_curl("l_", "index", 1)
	eq(poser.mirror(), false)
	eq(poser.load(pose.new()), false)
	eq(poser.loosen_cape(true), false)
	eq(poser.edited(), false)
	eq(poser.reset_part(), false, "nothing picked")
end)

test("a click on a creature picks it, and a click beside it lets go of the part", function()
	local poser, pose, unit = setup()
	local function to_screen(p) local d = p.y + 8 if d <= 0 then return nil end return 960 + p.x * 500 / d, 540 + (p.z - 1) * 500 / d, true end
	local c = { to_screen = to_screen, pose = { position = { x = 0, y = -8, z = 1 }, yaw = 0, pitch = 0, fov = 50 }, screen_h = 1080, dt = 0.016 }
	local a, b = place(pose, unit, unit.knees[1]), place(pose, unit, unit.feet[1])
	local x, y = to_screen({ x = (a[1] + b[1]) / 2, y = (a[2] + b[2]) / 2, z = (a[3] + b[3]) / 2 })
	c.mouse = { x = x, y = y, held = false, pressed = false }
	poser.input(c)
	eq(poser.hover and poser.hover.unit, unit, "under the mouse")
	c.mouse = { x = x, y = y, held = true, pressed = true }
	eq(poser.input(c), true)
	eq(poser.current.unit, unit)
	poser.select("#" .. unit.feet[1])
	c.mouse = { x = 100, y = 100, held = true, pressed = true }
	eq(poser.input(c), false)
	eq(poser.selected(), nil, "let go")
	eq(#poser.placed(c) > 5, true, "handles")
	-- It dies: the player is picked again.
	unit.alive = false
	poser.set_subjects({ { unit = poser.person.unit, name = "Player" } })
	eq(poser.current.creature, nil)
end)

test("a creature's pose isn't taken for a Helldiver's", function()
	local _, pose = setup()
	local data = { bones = { ["#4"] = { r = { 0, 0, 0, 1 } }, head = { r = { 0, 0, 0, 1 } } } }
	eq(pose.clean(data).bones["#4"], nil)
	eq(pose.copy(data).bones["#4"] ~= nil, true)
end)

return T
