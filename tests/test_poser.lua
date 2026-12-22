-- Posing by handles (src/poser.lua) on a stand-in Helldiver.
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end
local engine = dofile("tests/engine.lua")

local function gap(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) end

local function setup()
	local pose, unit, index = engine()
	local poser = obsidian.module("src/poser")
	poser.set_subjects({ { unit = unit, name = "Player" } })
	return poser, pose, unit, index
end

-- Drags a node by an offset in the level, as the mouse would.
local function drag(poser, pose, id, by)
	local s, n = poser.current, poser.BY_ID[id]
	local from = poser.start_of(s, n)
	local target = pose.add(poser.place_of(s, n), by)
	poser.note()
	poser.move(s, n, from, target)
	pose.apply()
	return target
end

test("a dragged hand goes to the mouse, and the arm keeps its lengths", function()
	local poser, pose, unit = setup()
	local before = gap(unit.world("l_elbow"), unit.world("l_wrist"))
	local foot = unit.world("l_foot")
	local target = drag(poser, pose, "l_hand", { -0.1, -0.15, 0.3 })
	near(gap(unit.world("l_wrist"), target), 0, "at the target", 2e-3)
	near(gap(unit.world("l_elbow"), unit.world("l_wrist")), before, "forearm", 1e-6)
	near(gap(unit.world("l_foot"), foot), 0, "the foot stays")
end)

test("a hand pulled out of reach stretches the arm and no farther", function()
	local poser, pose, unit = setup()
	drag(poser, pose, "r_hand", { -3, 0, 0 })
	local reach = gap(unit.world("r_shoulder"), unit.world("r_wrist"))
	local arm = gap(unit.world("r_shoulder"), unit.world("r_elbow")) + gap(unit.world("r_elbow"), unit.world("r_wrist"))
	near(reach, arm, "straight", 2e-3)
end)

test("an elbow swings and the hand stays", function()
	local poser, pose, unit = setup()
	local hand, elbow = unit.world("l_wrist"), unit.world("l_elbow")
	drag(poser, pose, "l_elbow", { 0.1, 0.2, 0.2 })
	near(gap(unit.world("l_wrist"), hand), 0, "hand", 1e-3)
	eq(gap(unit.world("l_elbow"), elbow) > 0.05, true, "the elbow moved")
end)

test("the hips sink and the feet stay flat where they stand", function()
	local poser, pose, unit = setup()
	local foot, turn = unit.world("r_foot")
	local hips = unit.world("boss")
	drag(poser, pose, "hips", { 0.05, 0, -0.3 })
	near(unit.world("boss")[3], hips[3] - 0.3, "hips", 1e-6)
	near(gap(unit.world("r_foot"), foot), 0, "foot", 2e-3)
	local _, after = unit.world("r_foot")
	near(math.abs(turn[1] * after[1] + turn[2] * after[2] + turn[3] * after[3] + turn[4] * after[4]), 1, "flat", 1e-6)
	poser.feet = false
	drag(poser, pose, "hips", { 0, 0, 0.5 })
	near(unit.world("r_foot")[3], foot[3] + 0.5, "with the feet let go, they come along", 2e-3)
end)

test("the chest leans toward the mouse over three bones", function()
	local poser, pose, unit = setup()
	local pivot = unit.world("spine1")
	local target = drag(poser, pose, "chest", { 0.3, 0, 0 })
	local top = unit.world("spine4")
	eq(top[1] > 0.1, true, "leans, x " .. top[1])
	eq(poser.current.data.bones.spine2 ~= nil and poser.current.data.bones.spine3 ~= nil, true, "shared")
	eq(target[1] > pivot[1], true)
end)

test("the cape's strips follow and never stretch", function()
	local poser, pose, unit = setup()
	local target = drag(poser, pose, "cape_l", { 0.1, 0.4, 0.3 })
	eq(gap(unit.world("l_cape_ragdoll5"), target) < 0.05, true, "at the mouse: " .. gap(unit.world("l_cape_ragdoll5"), target))
	near(gap(unit.world("l_cape_ragdoll4"), unit.world("l_cape_ragdoll5")), gap(pose.REST.l_cape_ragdoll4.p, pose.REST.l_cape_ragdoll5.p), "length", 1e-4)
end)

test("the first change holds the cape on the back", function()
	local poser, pose, unit = setup()
	eq(poser.edited(), false, "nothing yet")
	drag(poser, pose, "head", { 0.1, 0, 0 })
	eq(poser.current.data.bones.r_cape_ragdoll4 ~= nil, true, "held")
	eq(poser.edited(), true, "edited")
	poser.undo()
	eq(poser.edited(), false, "undone")
	pose.apply()
	near(gap(unit.world("head_tip"), pose.REST.head_tip.p), 0, "back", 2e-3)
	poser.redo()
	pose.apply()
	eq(gap(unit.world("head_tip"), pose.REST.head_tip.p) > 0.05, true, "and again")
end)

test("the sliders read back what they set, in degrees from the animation", function()
	local poser, pose = setup()
	for _, id in ipairs({ "head", "chest", "l_hand", "r_foot", "hips", "place", "cape", "r_elbow" }) do
		local n = poser.BY_ID[id]
		poser.set_value(n, 1, 20)
		pose.apply()
		poser.set_value(n, 3, -35)
		pose.apply()
		local v = poser.values(n)
		near(v[1], 20, id .. " bend", 1e-3) near(v[2], 0, id .. " swing", 1e-3) near(v[3], -35, id .. " twist", 1e-3)
	end
	-- A slider sends many values, and they undo together.
	local steps = #poser.current.undo
	poser.set_value(poser.BY_ID.head, 1, 21)
	poser.set_value(poser.BY_ID.head, 1, 22)
	eq(#poser.current.undo, steps + 1, "one step")
end)

test("the place moves over the ground and goes away at zero", function()
	local poser, pose, unit = setup()
	drag(poser, pose, "place", { 1, 2, 0 })
	near(unit.world("root")[2], 2, "moved", 1e-6)
	poser.set_root(1, 0) poser.set_root(2, 0)
	eq(poser.current.data.root, nil, "nothing left of it")
	poser.set_root("size", 2)
	near(poser.root_value("size"), 2, "size")
end)

test("a closed hand brings the fingertips to the palm, on both hands alike", function()
	local poser, pose, unit = setup()
	poser.set_hand("l_", "open")
	pose.apply()
	local open = gap(unit.world("l_finger_middle3"), unit.world("l_wrist"))
	poser.set_hand("l_", "fist") poser.set_hand("r_", "fist")
	pose.apply()
	local shut = gap(unit.world("l_finger_middle3"), unit.world("l_wrist"))
	eq(shut < open - 0.04, true, open .. " to " .. shut)
	near(gap(unit.world("r_finger_middle3"), unit.world("r_wrist")), shut, "right", 0.004)
	eq(poser.hand_value("l_"), "fist")
	poser.set_curl("l_", "index", 0.3)
	eq(poser.hand_value("l_"), "custom")
	poser.set_hand("l_", "game")
	eq(poser.hand_value("l_"), "game")
end)

test("every finger closes toward the palm, never backwards", function()
	local poser, pose, unit = setup()
	for _, side in ipairs({ { "l_", 1 }, { "r_", -1 } }) do
		for _, id in ipairs({ "index", "middle", "ring", "pinky" }) do
			local tip = side[1] .. "finger_" .. id .. "3"
			poser.set_hand(side[1], "open") pose.apply()
			local open = unit.world(tip)
			poser.set_hand(side[1], "grip") pose.apply()
			-- With the arms at the sides the palms face the body.
			local inward = (open[1] - unit.world(tip)[1]) * side[2]
			eq(inward > 0.01, true, tip .. " went " .. inward)
		end
	end
end)

test("a dragged finger bends and turns to the mouse, and the sliders follow, on both hands", function()
	local poser, pose, unit = setup()
	for _, side in ipairs({ "l_", "r_" }) do
		for _, f in ipairs(poser.FINGERS) do
			local tip = side .. "finger_" .. f.id .. "3"
			-- A place the finger can reach: where another curl and turn put it.
			poser.set_curl(side, f.id, 0.7) poser.set_spread(side, f.id, 12)
			pose.apply()
			near(poser.curl_value(side, f.id), 0.7, tip .. " curl", 1e-3) near(poser.spread_value(side, f.id), 12, tip .. " spread", 1e-2)
			local want = unit.world(tip)
			poser.set_curl(side, f.id, 0) poser.set_spread(side, f.id, 0)
			pose.apply()
			drag(poser, pose, side .. f.id, pose.sub(want, unit.world(tip)))
			near(gap(unit.world(tip), want), 0, tip, 2e-3)
			near(poser.curl_value(side, f.id), 0.7, tip .. " bent", 0.05)
			near(poser.spread_value(side, f.id), 12, tip .. " turned", 1.5)
			poser.undo()
			near(poser.curl_value(side, f.id), 0, tip .. " undone", 1e-3)
		end
	end
end)

test("a finger turned to a side goes toward the thumb, on both hands", function()
	local poser, pose, unit = setup()
	for _, side in ipairs({ "l_", "r_" }) do
		poser.set_hand(side, "open") pose.apply()
		local thumb, tip = unit.world(side .. "finger_thumb_1"), side .. "finger_index3"
		local before = gap(unit.world(tip), thumb)
		poser.set_spread(side, "index", 20) pose.apply()
		eq(gap(unit.world(tip), thumb) < before, true, side)
	end
end)

test("the hand's shape is known after undo and on the mirrored hand", function()
	local poser, pose = setup()
	poser.set_hand("l_", "fist")
	pose.apply()
	poser.mirror("l")
	pose.apply()
	eq(poser.hand_value("r_"), "fist", "mirrored")
	poser.set_hand("l_", "open")
	poser.undo()
	eq(poser.hand_value("l_"), "fist", "undone")
end)

test("fingers have handles once the hand is picked and close", function()
	local poser, pose, unit = setup()
	local function count(c)
		local n = 0
		for _, o in ipairs(poser.placed(c)) do if o.node.kind == "finger" then n = n + 1 end end
		return n
	end
	local wrist = unit.world("l_wrist")
	local function from(far)
		local function to_screen(p) local d = p.y - wrist[2] + far if d <= 0 then return nil end return 960 + (p.x - wrist[1]) * 1000 / d, 540 + (p.z - wrist[3]) * 1000 / d, true end
		return { to_screen = to_screen, pose = { position = { x = wrist[1], y = wrist[2] - far, z = wrist[3] }, fov = 50 }, screen_h = 1080 }
	end
	eq(count(from(1)), 0, "not picked")
	poser.select("l_hand")
	eq(count(from(1)), 5, "close")
	eq(count(from(6)), 0, "far")
	poser.select("l_index")
	eq(count(from(1)), 5, "the other fingers stay")
	eq(#poser.rings(from(1)), 0, "no rings on a finger")
end)

test("undo, reset and mirror work on the picked Helldiver alone", function()
	local pose, one = engine()
	local two = { alive = true, nodes = {} }
	for i, n in pairs(one.nodes) do two.nodes[i] = { p = n.p, r = n.r, s = n.s } end
	local poser = obsidian.module("src/poser")
	poser.set_subjects({ { unit = one, name = "Player" }, { unit = two, name = "Bot" } })
	poser.set_value(poser.BY_ID.head, 1, 30)
	poser.pick(two)
	eq(poser.edited(poser.current), false, "the bot isn't posed")
	eq(poser.undo(), false, "nothing to undo there")
	poser.select("l_hand")
	poser.set_value(poser.BY_ID.l_hand, 1, 30)
	pose.apply()
	poser.mirror()
	pose.apply()
	eq(poser.reset_part(), true)
	poser.reset_all()
	eq(poser.edited(poser.current), false, "reset")
	eq(poser.edited(), true, "the player is still posed")
	-- A bot that leaves is let go, and the player is picked again.
	two.alive = false
	poser.set_subjects({ { unit = one, name = "Player" } })
	eq(poser.current.unit, one)
	poser.stop()
	eq(next(pose.held), nil, "all let go")
end)

-- A camera 5 m away looking along +y: 100 pixels to a metre at the Helldiver.
local function view()
	local function to_screen(p) local d = p.y + 5 if d <= 0 then return nil end return 960 + p.x * 500 / d, 540 + (p.z - 1) * 500 / d, true end
	return { to_screen = to_screen, pose = { position = { x = 0, y = -5, z = 1 }, yaw = 0, pitch = 0, fov = 50 }, screen_h = 1080, dt = 0.016 }
end

test("the mouse picks a handle, drags it and lets go as one undo step", function()
	local poser, pose, unit = setup()
	local c = view()
	local p = unit.world("l_wrist")
	local x, y = c.to_screen({ x = p[1], y = p[2], z = p[3] })
	c.mouse = { x = x, y = y, held = false, pressed = false }
	eq(poser.input(c), false, "hovering takes nothing")
	eq(poser.hover.node, "l_hand", "hovered")
	c.mouse = { x = x, y = y, held = true, pressed = true }
	eq(poser.input(c), true, "taken")
	for i = 1, 10 do
		c.mouse = { x = x - i * 2, y = y + i * 4, held = true, pressed = false }
		poser.input(c)
		pose.apply()
	end
	local q = unit.world("l_wrist")
	local x2, y2 = c.to_screen({ x = q[1], y = q[2], z = q[3] })
	near(x2, x - 20, "x follows", 1.5) near(y2, y + 40, "y follows", 1.5)
	c.mouse = { x = x - 20, y = y + 40, held = false, pressed = false }
	poser.input(c)
	eq(poser.drag, nil, "let go")
	eq(#poser.current.undo, 1, "one step")
	eq(poser.selected().id, "l_hand")
	eq(#poser.rings(c), 3, "three rings")
	-- The elbow's handle comes up with the hand.
	local found = false
	for _, n in ipairs(poser.shown()) do found = found or n.id == "l_elbow" end
	eq(found, true, "elbow shown")
end)

test("a click alone changes nothing, and the panel keeps the mouse", function()
	local poser, _, unit = setup()
	local c = view()
	local p = unit.world("head_tip")
	local x, y = c.to_screen({ x = p[1], y = p[2], z = p[3] })
	c.over_panel = true
	c.mouse = { x = x, y = y, held = true, pressed = true }
	eq(poser.input(c), false, "under the panel")
	c.over_panel = false
	poser.input(c)
	c.mouse = { x = x, y = y, held = false }
	poser.input(c)
	eq(poser.edited(), false, "picked, not posed")
	eq(#poser.current.undo, 0, "nothing to undo")
end)

test("a ring turns the part the way it's dragged", function()
	local poser, pose, unit = setup()
	local c = view()
	poser.select("head")
	local ring = poser.rings(c)[3]
	local a, b
	for i = 1, #ring.points - 1 do if ring.points[i].near and ring.points[i + 1].near and not a then a, b = ring.points[i + 4], ring.points[i + 5] end end
	local mx, my = (a.x + b.x) / 2, (a.y + b.y) / 2
	c.mouse = { x = mx, y = my, held = true, pressed = true }
	eq(poser.input(c), true)
	eq(poser.drag.ring ~= nil, true, "a ring")
	c.mouse = { x = mx + (b.x - a.x) * 2, y = my + (b.y - a.y) * 2, held = true }
	poser.input(c)
	pose.apply()
	local v = poser.values(poser.BY_ID.head)
	eq(math.abs(v[1]) + math.abs(v[2]) + math.abs(v[3]) > 5, true, "turned")
end)

return T
