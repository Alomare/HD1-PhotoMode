-- The pose as data (src/pose.lua): held on a stand-in unit, mirrored, and written as text and read back.
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

local engine = dofile("tests/engine.lua")

local function same(a, b, what, tolerance)
	local d = math.abs(a[1] * b[1] + a[2] * b[2] + a[3] * b[3] + a[4] * b[4])
	near(d, 1, what, tolerance or 1e-4)
end

test("a pose is held over the animation, and let go to what it was", function()
	local pose, unit, index = engine()
	local i = index.l_elbow
	local was = unit.nodes[i].r
	local bent = pose.about({ 0, 0, 1 }, 1)
	local data = { version = 1, bones = { l_elbow = { r = bent } } }
	pose.hold(unit, data)
	pose.apply()
	same(unit.nodes[i].r, bent, "bent")
	unit.nodes[i].r = was -- the animation's next frame
	pose.apply()
	same(unit.nodes[i].r, bent, "bent again")
	data.bones.l_elbow = nil
	pose.apply()
	same(unit.nodes[i].r, was, "the bone alone let go")
	data.bones.l_elbow = { r = bent }
	pose.apply()
	pose.release(unit)
	same(unit.nodes[i].r, was, "all let go")
	eq(next(pose.held), nil, "nothing held")
end)

test("the root moves in the Helldiver's own axes, turns and grows, and goes back", function()
	local pose, unit = engine()
	unit.nodes[0].p, unit.nodes[0].r = { 10, 20, 1 }, pose.about({ 0, 0, 1 }, math.pi / 2)
	local data = pose.new()
	data.root = { p = { 0, 2, 0.5 }, r = pose.about({ 0, 0, 1 }, math.pi / 2), size = 2 }
	local h = pose.hold(unit, data)
	pose.apply()
	near(unit.nodes[0].p[1], 8, "x", 1e-6) near(unit.nodes[0].p[2], 20, "y", 1e-6) near(unit.nodes[0].p[3], 1.5, "z", 1e-6)
	same(unit.nodes[0].r, { 0, 0, 1, 0 }, "turned half round")
	near(unit.nodes[0].s[1], 2, "size")
	h.hidden = true
	unit.nodes[0].s = { 1e-4, 1e-4, 1e-4 }
	pose.apply()
	near(unit.nodes[0].s[1], 1e-4, "a hidden Helldiver stays hidden")
	h.hidden = false
	pose.release(unit)
	near(unit.nodes[0].p[1], 10, "back x") near(unit.nodes[0].s[1], 1, "back size")
end)

test("a held cape is taken from the physics, and given back", function()
	local pose, unit = engine()
	local data = pose.new()
	pose.hold(unit, data)
	pose.apply()
	eq(unit.actors[0].kinematic, false, "not while other bones are held")
	data.bones = pose.read(unit, { "l_cape_ragdoll4" })
	pose.apply()
	eq(unit.actors[0].kinematic, true, "held")
	pose.release(unit)
	eq(unit.actors[0].kinematic, false, "given back")
	eq(unit.actors[1].kinematic, true, "the body's stays")
end)

test("a unit that is gone is let go without an error", function()
	local pose, unit = engine()
	pose.hold(unit, pose.new())
	unit.alive = false
	pose.apply()
	eq(next(pose.held), nil, "forgotten")
	eq(pose.release(unit), false, "nothing to release")
end)

test("the skeleton at rest is its own mirror image", function()
	local pose, unit = engine()
	local bones = pose.capture(unit).bones
	local out = pose.mirror(bones)
	-- The hips are the one bone whose axes at rest lean to a side.
	for _, n in ipairs({ "boss", "spine3", "head", "l_shoulder", "r_shoulder", "l_elbow", "r_wrist", "l_knee", "r_foot", "l_cape_ragdoll4" }) do
		same(out[n].r, bones[n].r, n, 2e-3)
	end
end)

test("mirrored twice, a pose is itself, and one side copies to the other", function()
	local pose, unit = engine()
	local bones = pose.capture(unit).bones
	bones.l_elbow.r = pose.unit(pose.mul(bones.l_elbow.r, pose.about({ 0, 0, 1 }, 0.9)))
	bones.head.r = pose.unit(pose.mul(bones.head.r, pose.about({ 1, 0, 0 }, 0.4)))
	bones.boss.p = { 0.2, 0, 1 }
	local once = pose.mirror(bones)
	near(once.boss.p[1], -0.2, "the body's place")
	same(once.l_elbow.r, pose.rest_turn("l_elbow"), "the bend left the left arm", 2e-3)
	local twice = pose.mirror(once)
	for name, b in pairs(bones) do same(twice[name].r, b.r, name, 1e-6) end
	local copied = pose.mirror(bones, "l")
	same(copied.l_elbow.r, bones.l_elbow.r, "the left stays")
	same(copied.head.r, bones.head.r, "the head stays")
	same(copied.r_elbow.r, once.r_elbow.r, "the right took the bend")
end)

test("a pose survives as text", function()
	local pose, unit = engine()
	local data = pose.capture(unit)
	data.root = { p = { 1, -2.5, 0 }, r = { 0, 0, 0, 1 }, size = 1.5 }
	local text = pose.encode(data)
	local back = assert(pose.decode(text))
	for name, b in pairs(data.bones) do same(back.bones[name].r, b.r, name) end
	near(back.root.p[2], -2.5, "root") near(back.root.size, 1.5, "size")
	near(back.bones.boss.p[3], data.bones.boss.p[3], "place", 1e-4)
	-- The text is a Lua module as it stands.
	local chunk = assert(loadstring(text))
	near(chunk().bones.head.r[4], data.bones.head.r[4], "as Lua", 1e-4)
end)

test("text that isn't a pose is turned down, and is never run", function()
	local pose = engine()
	RAN = nil
	for _, text in ipairs({ "", "hello", "return os.exit()", "return { bones = { head = (function() RAN = true end)() } }", "return { bones = ", "return 5",
		"return { version = 99, bones = {} }" }) do
		eq(pose.decode(text), nil, text)
	end
	eq(RAN, nil, "nothing ran")
	local data = assert(pose.decode("-- a note\nreturn { version = 1, bones = { tail = { r = { 0, 0, 0, 1 } }, head = { r = { 0, 0, 0, 2 } }, neck = { r = { 1 } } } }"))
	eq(data.bones.tail, nil, "no such bone")
	eq(data.bones.neck, nil, "no such rotation")
	near(data.bones.head.r[4], 1, "made a unit rotation")
end)

test("the neutral pose faces ahead, as the game's animations do", function()
	local pose = engine()
	local data = obsidian.module("src/poses").neutral()
	-- The skeleton at rest faces the other way: its toes point down the y axis.
	eq(pose.REST.l_toe.p[2] < pose.REST.l_foot.p[2], true)
	local turned = pose.mul(pose.model(data.bones).head, pose.inv(pose.REST.head.r))
	near(pose.rotate(turned, { 0, -1, 0 })[2], 1, "face", 1e-4)
	near(data.bones.boss.p[2], -pose.REST.boss.p[2], "body's place")
end)

return T
