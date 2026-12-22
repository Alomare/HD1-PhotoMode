-- Posing in the picture: handles on a Helldiver's body to click and drag, a turn about each axis of the
-- part picked, values for the panel's sliders, and undo. The poses themselves are plain data held on the
-- unit by src/pose.lua.
--
-- Hands and feet pull the arm or leg along; elbows and knees swing it about the line from the shoulder to
-- the hand. The chest and the head lean toward the mouse, shared over their bones. The hips move the body
-- while the feet stay where they stand. The cape's handles drag the ends of its four strips. Fingers get
-- handles while the hand is picked and close enough to tell them apart.
--
-- Enemies and other characters have handles on the joints src/creature.lua finds: a drag pulls the limb
-- along, or moves the body.
local pose = obsidian.module("src/pose")
local creature = obsidian.module("src/creature")

local M = { subjects = {}, order = {}, current = nil, person = nil, handles = "body", drag = nil, hover = nil, feet = true, clock = 0, on_change = nil }

local V, about = pose, pose.about
local pi = math.pi

M.UNDO = 60          -- steps kept
M.HIT = 13           -- pixels a handle answers within, on a 1080-line screen
M.RING_HIT = 7
M.RING_SHARE = 0.085 -- a ring's radius, as a share of the distance to the camera
M.RING_STEPS = 48
M.FINGER_ROOM = 34   -- pixels between the first and the last knuckle for the fingers' handles to show
M.CROWD = 20         -- pixels between two handles of a creature, or the later one stays out
M.BODY_HIT = 16      -- pixels from a limb a click picks another character within
M.PUSH = 0.05        -- metres a wheel step pushes a dragged handle away from the camera

local CAPES = { l = "l_cape_ragdoll", lb = "l_back_cape_ragdoll", rb = "r_back_cape_ragdoll", r = "r_cape_ragdoll" }

local function limb(side, a, b, c) return { side .. a, side .. b, side .. c } end

-- id, label, kind (what a drag does), at (the bone the handle sits on), turns (the bones a ring or a
-- slider turns, from the body outward), owns (the bones Reset part lets go), along (the bone that shows
-- which way the part runs), with (the handle that brings this one up).
M.NODES = {
	{ id = "place", label = "Position", kind = "place", at = "root", turns = {}, owns = {}, set = "body" },
	{ id = "hips", label = "Hips", kind = "hips", at = "boss", turns = { "boss" }, owns = { "boss" }, set = "body" },
	{ id = "chest", label = "Chest", kind = "lean", at = "spine4", pivot = "spine1", turns = { "spine1", "spine2", "spine3" },
		owns = { "spine1", "spine2", "spine3", "spine4" }, along = "spine4", set = "body" },
	{ id = "head", label = "Head", kind = "lean", at = "head_tip", pivot = "neck", turns = { "neck", "head" }, owns = { "neck", "head" }, along = "head_tip", set = "body" },
}
for _, s in ipairs({ { "l_", "Left" }, { "r_", "Right" } }) do
	local arm, leg = limb(s[1], "shoulder", "elbow", "wrist"), limb(s[1], "thigh", "knee", "foot")
	local function add(n) n.set = "body" M.NODES[#M.NODES + 1] = n end
	add({ id = s[1] .. "hand", label = s[2] .. " hand", kind = "reach", at = arm[3], limb = arm, turns = { arm[3] }, owns = arm, along = s[1] .. "finger_middle1" })
	add({ id = s[1] .. "elbow", label = s[2] .. " elbow", kind = "swing", at = arm[2], limb = arm, turns = { arm[1] }, owns = { arm[1], arm[2] }, along = arm[2], with = s[1] .. "hand" })
	add({ id = s[1] .. "foot", label = s[2] .. " foot", kind = "reach", at = leg[3], limb = leg, turns = { leg[3] }, owns = { leg[1], leg[2], leg[3], s[1] .. "ball" }, keep = true, along = s[1] .. "ball" })
	add({ id = s[1] .. "knee", label = s[2] .. " knee", kind = "swing", at = leg[2], limb = leg, turns = { leg[1] }, owns = { leg[1], leg[2] }, keep = true, along = leg[2], with = s[1] .. "foot" })
end
M.FINGERS = { { id = "thumb_", label = "Thumb" }, { id = "index", label = "Index finger" }, { id = "middle", label = "Middle finger" }, { id = "ring", label = "Ring finger" }, { id = "pinky", label = "Little finger" } }
local function finger_bone(side, id, i) return side .. "finger_" .. id .. i end
for _, s in ipairs({ { "l_", "Left " }, { "r_", "Right " } }) do
	for _, f in ipairs(M.FINGERS) do
		local bones = { finger_bone(s[1], f.id, 1), finger_bone(s[1], f.id, 2), finger_bone(s[1], f.id, 3) }
		M.NODES[#M.NODES + 1] = { id = s[1] .. f.id, label = s[2] .. f.label:lower():gsub(" finger", ""), kind = "finger", at = bones[3], side = s[1], finger = f.id, turns = {}, owns = bones, chain = bones, with = s[1] .. "hand", set = "body" }
	end
end
do
	local all, tops = {}, {}
	for _, c in ipairs({ { "l", "Cape left" }, { "lb", "Cape left middle" }, { "rb", "Cape right middle" }, { "r", "Cape right" } }) do
		local n = CAPES[c[1]]
		local chain = { n .. 1, n .. 2, n .. 4, n .. 5 }
		tops[#tops + 1] = n .. 1
		for _, b in ipairs(chain) do all[#all + 1] = b end
		M.NODES[#M.NODES + 1] = { id = "cape_" .. c[1], label = c[2], kind = "strip", at = n .. 5, chain = chain, turns = { n .. 1 }, owns = chain, along = n .. 2, set = "cape" }
	end
	M.NODES[#M.NODES + 1] = { id = "cape", label = "Whole cape", kind = "cape", at = "spine4", tops = tops, turns = tops, apart = true, owns = all, along = CAPES.lb .. 2, set = "cape" }
end
M.BY_ID = {}
for _, n in ipairs(M.NODES) do M.BY_ID[n.id] = n end

-- ---- a part's own axes ----------------------------------------------------------------------------------

M.AXES = {
	{ id = "x", label = "Bend", color = { 235, 80, 70 } },
	{ id = "y", label = "Swing", color = { 110, 220, 90 } },
	{ id = "z", label = "Twist", color = { 80, 150, 255 } },
}

local IDENTITY = { 0, 0, 0, 1 }

local from_axes = V.from_axes

-- A bone's axes for posing, in the bone's own space: z runs along the part (Twist), x across the body
-- (Bend), y the way the body faces at rest (Swing).
local frames = {}
function M.frame_of(name, along)
	local key = name .. "|" .. tostring(along)
	if frames[key] then return frames[key] end
	local b, to = pose.REST[name], along and pose.REST[along]
	local z = to and V.dir(V.sub(to.p, b.p)) or { 0, 0, 1 }
	local ahead = math.abs(z[2]) > 0.9 and { 0, 0, 1 } or { 0, -1, 0 }
	local x = V.dir(V.cross(ahead, z))
	local y = V.cross(z, x)
	frames[key] = V.unit(V.mul(V.inv(b.r), from_axes(x, y, z)))
	return frames[key]
end

-- The skeleton of a character that isn't a Helldiver, read the first time it's needed. false: nothing to pose.
local function rig_of(s)
	if not s.creature then return nil end
	if s.rig == nil then
		local ok, rig = pcall(creature.rig, s.unit)
		s.rig = ok and rig or false
	end
	return s.rig or nil
end

local function parent_of(s, name)
	if s.creature then return rig_of(s).parent[name] end
	return pose.REST[name].parent
end

local function axes_in(s, name, along)
	if s.creature then return rig_of(s).frames[name] end
	return M.frame_of(name, along)
end

-- Every node of who is posed, for the panel's list.
function M.nodes()
	local s = M.current
	if not s then return {} end
	if s.creature then
		local rig = rig_of(s)
		return rig and rig.nodes or {}
	end
	return M.NODES
end

local function node_of(s, id)
	if s.creature then
		local rig = rig_of(s)
		return rig and rig.by_id[id] or nil
	end
	return M.BY_ID[id]
end

-- Degrees about x, then y, then z, as one turn, and back.
function M.turn_of(a)
	local r = pi / 180
	return V.mul(V.mul(about({ 0, 0, 1 }, a[3] * r), about({ 0, 1, 0 }, a[2] * r)), about({ 1, 0, 0 }, a[1] * r))
end

function M.angles_of(q)
	local x, y, z, w = q[1], q[2], q[3], q[4]
	local s = math.max(-1, math.min(1, 2 * (w * y - z * x)))
	local d = 180 / pi
	if math.abs(s) > 0.99999 then return { 2 * math.atan2(x, w) * d, (s > 0 and 90 or -90), 0 } end
	return { math.atan2(2 * (w * x + y * z), 1 - 2 * (x * x + y * y)) * d, math.asin(s) * d, math.atan2(2 * (w * z + x * y), 1 - 2 * (y * y + z * z)) * d }
end

-- ---- geometry, in the level's space ---------------------------------------------------------------------

-- The turn that takes direction d1 with side n1 to direction d2 with side n2 (each side square to it).
local function refit(d1, n1, d2, n2)
	local q = V.between(d1, d2)
	local n = V.rotate(q, n1)
	local angle = math.atan2(V.dot(V.cross(n, n2), d2), V.dot(n, n2))
	return V.unit(V.mul(about(d2, angle), q))
end

-- The turns of the upper and lower bone that bring c to the target, for joints a, b, c. side: the way the
-- joint bends where the limb is straight.
function M.reach(a, b, c, target, side)
	local ab, bc = V.sub(b, a), V.sub(c, b)
	local la, lb = V.length(ab), V.length(bc)
	local dab, dbc = V.dir(ab), V.dir(bc)
	local u1 = V.dir(V.sub(c, a)) or dab
	local u2 = V.dir(V.sub(target, a)) or u1
	local across = V.cross(dab, dbc)
	local n1 = V.length(across) > 0.02 and V.dir(across) or nil
	if not n1 then
		-- Straight: the side given, squared up to the limb.
		n1 = V.dir(V.sub(side, V.rotate(IDENTITY, { dab[1] * V.dot(side, dab), dab[2] * V.dot(side, dab), dab[3] * V.dot(side, dab) }))) or V.dir(V.cross(dab, { 1, 0, 0 }))
	end
	local d = math.max(math.abs(la - lb) + 0.01 * la, math.min(la + lb - 0.0005 * la, V.length(V.sub(target, a))))
	local n2 = V.rotate(V.between(u1, u2), n1)
	local cos_a = math.max(-1, math.min(1, (la * la + d * d - lb * lb) / (2 * la * d)))
	local dab2 = V.rotate(about(n2, -math.acos(cos_a)), u2)
	local b2 = V.add(a, dab2, la)
	local dbc2 = V.dir(V.sub(V.add(a, u2, d), b2))
	return refit(dab, n1, dab2, n2), refit(dbc, n1, dbc2, n2)
end

-- The turn about the line from a to c that swings the joint b toward the target.
function M.swing(a, b, c, target)
	local axis = V.dir(V.sub(c, a))
	if not axis then return IDENTITY end
	local function off(p)
		local v = V.sub(p, a)
		return V.add(v, axis, -V.dot(v, axis))
	end
	local from, to = off(b), off(target)
	if V.length(from) < 0.005 or V.length(to) < 0.005 then return IDENTITY end
	return about(axis, math.atan2(V.dot(V.cross(from, to), axis), V.dot(from, to)))
end

-- The turns of a chain's bones that bring the end to the target. places: the bones' places, the end's
-- last. Answers one turn for each bone but the end.
function M.strip(places, target)
	local p, turns = {}, {}
	for i, v in ipairs(places) do p[i] = { v[1], v[2], v[3] } end
	for i = 1, #p - 1 do turns[i] = IDENTITY end
	for _ = 1, 40 do
		if V.length(V.sub(p[#p], target)) < 0.002 then break end
		for i = #p - 1, 1, -1 do
			local from, to = V.dir(V.sub(p[#p], p[i])), V.dir(V.sub(target, p[i]))
			if from and to then
				-- Part of the way each time, so the bend spreads over the chain.
				local q = V.share(V.between(from, to), 0.5)
				for j = i, #p - 1 do turns[j] = V.unit(V.mul(q, turns[j])) end
				for j = i + 1, #p do p[j] = V.add(p[i], V.rotate(q, V.sub(p[j], p[i]))) end
			end
		end
	end
	return turns
end

-- ---- who is posed ---------------------------------------------------------------------------------------

-- Who can be posed, the player's Helldiver first. list: { { unit, name, creature }, ... }. The ones that are
-- gone are let go, and the picked one stays picked while it's there. M.person: the Helldiver picked last.
function M.set_subjects(list)
	local seen = {}
	M.order = {}
	for _, e in ipairs(list) do
		local s = M.subjects[e.unit] or { unit = e.unit, data = pose.new(), undo = {}, redo = {} }
		s.name, s.creature = e.name, e.creature == true or nil
		M.subjects[e.unit], seen[e.unit] = s, true
		M.order[#M.order + 1] = s
	end
	for unit in pairs(M.subjects) do
		if not seen[unit] then
			pose.release(unit)
			M.subjects[unit] = nil
		end
	end
	if not (M.current and seen[M.current.unit]) then M.current, M.drag = M.order[1], nil end
	if not (M.person and seen[M.person.unit]) then
		M.person = M.order[1] and not M.order[1].creature and M.order[1] or nil
	end
end

function M.pick(unit)
	local s = M.subjects[unit]
	if not s or (s.creature and not rig_of(s)) then return false end
	if s.creature and M.handles == "cape" then M.handles = "body" end
	if not s.creature then M.person = s end
	if s ~= M.current then M.current, M.drag, M.hover = s, nil, nil end
	return true
end

function M.selected() return M.current and M.current.selected and node_of(M.current, M.current.selected) or nil end

function M.select(id)
	if M.current then M.current.selected = id end
	local n = M.current and id and node_of(M.current, id)
	if n and M.handles ~= "off" then M.handles = n.set end
end

-- Whether anything was posed or moved, on one Helldiver or on any of them.
function M.edited(s)
	if s then return next(s.data.bones) ~= nil or s.data.root ~= nil end
	for _, one in pairs(M.subjects) do if M.edited(one) then return true end end
	return false
end

-- ---- undo -----------------------------------------------------------------------------------------------

-- Notes the pose before a change. key: changes with the same key within a moment are one step, as a slider
-- sends many.
function M.note(key)
	local s = M.current
	if not s then return end
	if key and s.last_key == key and M.clock - (s.last_at or -9) < 0.8 then
		s.last_at = M.clock
		return
	end
	s.last_key, s.last_at = key, M.clock
	s.undo[#s.undo + 1] = pose.copy(s.data)
	if #s.undo > M.UNDO then table.remove(s.undo, 1) end
	s.redo = {}
end

local function put(s, data)
	s.data = data
	s.last_key = nil
	pose.hold(s.unit, data)
	if M.on_change then M.on_change() end
end

function M.undo()
	local s = M.current
	if not s or #s.undo == 0 then return false end
	s.redo[#s.redo + 1] = pose.copy(s.data)
	put(s, table.remove(s.undo))
	return true
end

function M.redo()
	local s = M.current
	if not s or #s.redo == 0 then return false end
	s.undo[#s.undo + 1] = pose.copy(s.data)
	put(s, table.remove(s.redo))
	return true
end

-- ---- changes --------------------------------------------------------------------------------------------

local function g(name) return rawget(_G, name) end

-- A bone's place and rotation in the level.
local function world(unit, name)
	local U = g("Unit")
	local i = name == "root" and 0 or pose.node(unit, name)
	if not i then return nil end
	local p = U.world_position(unit, i)
	local x, y, z, w = g("Quaternion").to_elements(U.world_rotation(unit, i))
	return { p = { p.x, p.y, p.z }, r = { x, y, z, w } }
end
M.world = world

local function set_bone(s, name, r, p)
	local b = s.data.bones[name]
	if not b then
		b = pose.read(s.unit, { name })[name]
		if not b then return end
		s.data.bones[name] = b
	end
	b.r = V.unit(r)
	if p then b.p = p end
end

-- The cape is moved by the game on its own and stays behind when a stopped Helldiver moves, so the first
-- change holds it on the back as it hangs.
local function hold_cape(s)
	if s.creature then return end
	if s.data.bones[CAPES.l .. 1] or s.loose then return end
	local names = {}
	for name in pairs(pose.CAPE) do names[#names + 1] = name end
	for name, b in pairs(pose.read(s.unit, names)) do s.data.bones[name] = b end
end

local function touch(s)
	hold_cape(s)
	pose.hold(s.unit, s.data)
end

local function root_of(s)
	if not s.data.root then s.data.root = { p = { 0, 0, 0 }, r = { 0, 0, 0, 1 }, size = 1 } end
	return s.data.root
end

local function root_done(s)
	local r = s.data.root
	if r and V.length(r.p) < 1e-5 and math.abs(r.r[4]) > 0.9999999 and math.abs(r.size - 1) < 1e-5 then s.data.root = nil end
end

-- What a drag starts from: every bone it reads, in the level's space, and the parents' rotations.
local function start_of(s, node)
	local from = { bones = {} }
	local names = { node.at }
	for _, list in ipairs({ node.turns, node.lean or {}, node.limb or {}, node.chain or {}, node.tops or {}, { node.pivot } }) do
		for _, n in ipairs(list) do names[#names + 1] = n end
	end
	if node.kind == "hips" then
		for _, n in ipairs({ "l_thigh", "l_knee", "l_foot", "r_thigh", "r_knee", "r_foot" }) do names[#names + 1] = n end
	end
	for _, n in ipairs(names) do
		local up = parent_of(s, n)
		from.bones[n] = from.bones[n] or world(s.unit, n)
		if up then from.bones[up] = from.bones[up] or world(s.unit, up) end
	end
	if node.kind == "hips" or node.kind == "body" then
		from.body = pose.read(s.unit, { node.at })[node.at]
		local p = g("Unit").local_position(s.unit, pose.node(s.unit, node.at))
		from.body.p = { p.x, p.y, p.z }
	end
	from.root = pose.clean({ bones = {}, root = s.data.root or {} }).root
	local U = g("Unit")
	from.scale = 1
	local ok, sc = pcall(U.local_scale, s.unit, 0)
	if ok and sc then from.scale = sc.z end
	return from
end
M.start_of = start_of

-- A bone's rotation in its parent's space, from both in the level's.
local function inside(parent_r, r) return V.mul(V.inv(parent_r), r) end

local function apply_limb(s, from, chain, qa, qb, keep)
	local a, b, c = from.bones[chain[1]], from.bones[chain[2]], from.bones[chain[3]]
	local up = from.bones[pose.REST[chain[1]].parent]
	local ra, rb = V.mul(qa, a.r), V.mul(qb, b.r)
	set_bone(s, chain[1], inside(up.r, ra))
	set_bone(s, chain[2], inside(ra, rb))
	-- A foot stays flat as it was; a hand goes with the forearm.
	set_bone(s, chain[3], inside(keep and rb or b.r, c.r))
end

-- Turns a row of bones from the body outward by q in all, each taking an even share.
local function turn_row(s, from, bones, q)
	local before = from.bones[parent_of(s, bones[1])].r
	for i, name in ipairs(bones) do
		local r = V.mul(V.share(q, i / #bones), from.bones[name].r)
		set_bone(s, name, inside(before, r))
		before = r
	end
end

local function side_of(from, chain)
	-- The way a straight limb bends: across the limb's rest frame.
	local f = M.frame_of(chain[1], chain[2])
	return V.rotate(V.mul(from.bones[chain[1]].r, f), { 1, 0, 0 })
end

local function reach(s, from, chain, target, keep)
	local b = from.bones
	local qa, qb = M.reach(b[chain[1]].p, b[chain[2]].p, b[chain[3]].p, target, side_of(from, chain))
	apply_limb(s, from, chain, qa, qb, keep)
end

-- Moves a node to a target in the level, from where the drag started.
function M.move(s, node, from, target)
	touch(s)
	local b = from.bones
	local at = b[node.at].p
	if node.kind == "place" then
		local root = root_of(s)
		local base = pose.held[s.unit].base
		root.p = V.add(from.root.p, V.rotate(V.inv(base.r), V.sub(target, at)))
		root_done(s)
	elseif node.kind == "hips" or node.kind == "body" then
		local d = V.sub(target, at)
		local up = b[parent_of(s, node.at)]
		local inner = V.rotate(V.inv(up.r), d)
		local k = 1 / math.max(1e-6, from.scale)
		set_bone(s, node.at, from.body.r, V.add(from.body.p, inner, k))
		if M.feet and node.kind == "hips" then
			for _, side in ipairs({ "l_", "r_" }) do
				local chain = limb(side, "thigh", "knee", "foot")
				if b[chain[1]] then
					-- The hip joint has moved by d, and the foot stays.
					local qa, qb = M.reach(V.add(b[chain[1]].p, d), V.add(b[chain[2]].p, d), V.add(b[chain[3]].p, d), b[chain[3]].p, side_of(from, chain))
					apply_limb(s, from, chain, qa, qb, true)
				end
			end
		end
	elseif node.kind == "lean" then
		local pivot = b[node.pivot].p
		local d1, d2 = V.dir(V.sub(at, pivot)), V.dir(V.sub(target, pivot))
		if d1 and d2 then turn_row(s, from, node.lean or node.turns, V.between(d1, d2)) end
	elseif node.kind == "finger" then
		M.move_finger(s, node, from, target)
	elseif node.kind == "reach" then
		reach(s, from, node.limb, target, node.keep)
	elseif node.kind == "swing" then
		local chain = node.limb
		local q = M.swing(b[chain[1]].p, b[chain[2]].p, b[chain[3]].p, target)
		apply_limb(s, from, chain, q, q, node.keep)
	elseif node.kind == "strip" then
		local places = {}
		for i, n in ipairs(node.chain) do places[i] = b[n].p end
		local turns = M.strip(places, target)
		local before = b[parent_of(s, node.chain[1])].r
		for i, q in ipairs(turns) do
			local r = V.mul(q, b[node.chain[i]].r)
			set_bone(s, node.chain[i], inside(before, r))
			before = r
		end
	elseif node.kind == "cape" then
		-- The handle is the middle of the cape's hem, and every strip swings by the same turn.
		local pivot = from.pivot
		local d1, d2 = V.dir(V.sub(from.hem, pivot)), V.dir(V.sub(target, pivot))
		if d1 and d2 then M.turn(s, node, from, V.between(d1, d2)) end
	end
end

-- Turns a node by q, in the level's space, from where the drag started.
function M.turn(s, node, from, q)
	touch(s)
	if node.kind == "place" then
		local root = root_of(s)
		local base = pose.held[s.unit].base
		root.r = V.unit(V.mul(V.mul(V.inv(base.r), V.mul(q, base.r)), from.root.r))
		root_done(s)
	elseif node.apart then
		for _, name in ipairs(node.turns) do
			set_bone(s, name, inside(from.bones[pose.REST[name].parent].r, V.mul(q, from.bones[name].r)))
		end
	else
		turn_row(s, from, node.turns, q)
	end
end

-- The three directions a node turns about, in the level's space.
function M.axes_of(s, node)
	local r
	if node.kind == "place" then
		local w = world(s.unit, "root")
		r = w and w.r
	else
		local name = node.turns[#node.turns]
		local w = world(s.unit, name)
		r = w and V.mul(w.r, axes_in(s, name, node.along))
	end
	if not r then return nil end
	return { x = V.rotate(r, { 1, 0, 0 }), y = V.rotate(r, { 0, 1, 0 }), z = V.rotate(r, { 0, 0, 1 }) }
end

-- Where a node's handle is, in the level.
function M.place_of(s, node)
	if node.kind == "cape" then
		local sum = { 0, 0, 0 }
		for _, c in ipairs({ CAPES.lb .. 4, CAPES.rb .. 4 }) do
			local w = world(s.unit, c)
			if not w then return nil end
			sum = V.add(sum, w.p, 0.5)
		end
		return sum
	end
	local w = world(s.unit, node.at)
	return w and w.p
end

-- ---- values for sliders ---------------------------------------------------------------------------------

local function base_turn(s, name)
	local h = pose.held[s.unit]
	local was = h and h.was[name]
	if was then return was.r end
	local b = pose.read(s.unit, { name })[name]
	return b and b.r
end

-- How far a part is turned from the game's animation, in degrees: { bend, swing, twist }.
function M.values(node)
	local s = M.current
	if not (s and node) then return { 0, 0, 0 } end
	if node.kind == "place" then return M.angles_of(s.data.root and s.data.root.r or IDENTITY) end
	local name = node.turns[1]
	if not name then return { 0, 0, 0 } end
	local b = s.data.bones[name]
	local was = b and base_turn(s, name)
	if not was then return { 0, 0, 0 } end
	local f = axes_in(s, name, node.along)
	local a = M.angles_of(V.mul(V.mul(V.inv(f), V.mul(V.inv(was), b.r)), f))
	local n = node.apart and 1 or #node.turns
	return { a[1] * n, a[2] * n, a[3] * n }
end

function M.set_value(node, i, degrees)
	local s = M.current
	if not (s and node) then return end
	local a = M.values(node)
	M.note("value " .. node.id .. i)
	touch(s)
	a[i] = degrees
	if node.kind == "place" then
		root_of(s).r = M.turn_of(a)
		root_done(s)
		return
	end
	local n = node.apart and 1 or #node.turns
	local part = M.turn_of({ a[1] / n, a[2] / n, a[3] / n })
	for _, name in ipairs(node.turns) do
		local was = base_turn(s, name)
		if was then
			local f = axes_in(s, name, node.along)
			set_bone(s, name, V.mul(was, V.mul(V.mul(f, part), V.inv(f))))
		end
	end
end

-- The Helldiver's own place: side, forward, up in metres, and the size.
function M.root_value(k)
	local r = M.current and M.current.data.root
	if k == "size" then return r and r.size or 1 end
	return r and r.p[k] or 0
end

function M.set_root(k, v)
	local s = M.current
	if not s then return end
	M.note("root " .. k)
	touch(s)
	local r = root_of(s)
	if k == "size" then r.size = v else r.p[k] = v end
	root_done(s)
end

-- ---- fingers --------------------------------------------------------------------------------------------

-- Each finger's curl, from 0 (straight) to 1 (closed), thumb first.
M.HANDS = {
	{ id = "game", label = "Default" },
	{ id = "open", label = "Open", curl = { 0, 0, 0, 0, 0 } },
	{ id = "relaxed", label = "Relaxed", curl = { 0.25, 0.25, 0.3, 0.35, 0.4 } },
	{ id = "grip", label = "Grip", curl = { 0.5, 0.6, 0.65, 0.65, 0.65 } },
	{ id = "fist", label = "Fist", curl = { 0.9, 1, 1, 1, 1 } },
	{ id = "point", label = "Point", curl = { 0.8, 0, 1, 1, 1 } },
	{ id = "two", label = "Two fingers", curl = { 0.9, 0, 0, 1, 1 } },
	{ id = "thumb", label = "Thumb up", curl = { 0, 1, 1, 1, 1 } },
}
M.CURL = { finger = { -12, 78, -10, 88, -8, 55 }, thumb = { -5, 25, -5, 45, -5, 60 } } -- degrees at 0 and at 1, bone by bone

-- The direction a finger curls about, at rest: across the knuckles, so that it closes toward the palm. The fingers are
-- all but straight at rest: what bend they have doesn't tell which way that is, only the thumb's does.
local function curl_axis(side, id)
	local a, b, c = pose.REST[finger_bone(side, id, 1)].p, pose.REST[finger_bone(side, id, 2)].p, pose.REST[finger_bone(side, id, 3)].p
	if id == "thumb_" then return V.dir(V.cross(V.sub(b, a), V.sub(c, b))) end
	local first, last = pose.REST[finger_bone(side, "index", 1)].p, pose.REST[finger_bone(side, "pinky", 1)].p
	return V.dir(side == "l_" and V.sub(last, first) or V.sub(first, last))
end

M.CURL_MIN, M.CURL_MAX, M.SPREAD = -0.2, 1.1, 25 -- how far a finger goes, and degrees to a side

-- What a finger turns about, in each bone's own space: { curl, spread }. spread is square to curl and to the
-- finger, and a turn above 0 goes toward the thumb on both hands.
local finger_axes = {}
local function axes_of_finger(side, id)
	local key = side .. id
	if finger_axes[key] then return finger_axes[key] end
	local curl = curl_axis(side, id)
	local along = V.sub(pose.REST[finger_bone(side, id, 2)].p, pose.REST[finger_bone(side, id, 1)].p)
	local spread = V.dir(side == "l_" and V.cross(curl, along) or V.cross(along, curl))
	local out = {}
	for i = 1, 3 do
		local back = V.inv(pose.REST[finger_bone(side, id, i)].r)
		out[i] = { V.rotate(back, curl), V.rotate(back, spread) }
	end
	finger_axes[key] = out
	return out
end

local function range_of(id) return id == "thumb_" and M.CURL.thumb or M.CURL.finger end

-- A finger's three rotations for a curl, and degrees to a side at the knuckle.
function M.curl(side, id, amount, spread)
	local range, axes = range_of(id), axes_of_finger(side, id)
	local out = {}
	for i = 1, 3 do
		local name = finger_bone(side, id, i)
		local angle = range[i * 2 - 1] + (range[i * 2] - range[i * 2 - 1]) * amount
		local q = about(axes[i][1], math.rad(angle))
		if i == 1 and spread and spread ~= 0 then q = V.mul(about(axes[1][2], math.rad(spread)), q) end
		out[name] = V.unit(V.mul(pose.rest_turn(name), q))
	end
	return out
end

-- How far a finger is closed and turned to a side, read from the bones as they are, so it's right after
-- an undo, a mirrored or a loaded pose and in the game's own animations too.
function M.finger_state(s, side, id)
	local names = { finger_bone(side, id, 1), finger_bone(side, id, 2) }
	local axes, range = axes_of_finger(side, id), range_of(id)
	local now = {}
	for i, name in ipairs(names) do
		local b = s.data.bones[name] or pose.read(s.unit, { name })[name]
		if not b then return 0, 0 end
		local q = V.mul(V.inv(pose.rest_turn(name)), b.r)
		if q[4] < 0 then q = { -q[1], -q[2], -q[3], -q[4] } end
		now[i] = q
	end
	-- The middle joint only bends.
	local angle = math.deg(2 * math.atan2(V.dot(now[2], axes[2][1]), now[2][4]))
	local amount = (angle - range[3]) / (range[4] - range[3])
	local spread = math.deg(2 * math.atan2(V.dot(now[1], axes[1][2]), now[1][4]))
	return math.max(M.CURL_MIN, math.min(M.CURL_MAX, amount)), math.max(-M.SPREAD, math.min(M.SPREAD, spread))
end

local function set_finger(s, side, id, amount, spread)
	for name, r in pairs(M.curl(side, id, amount, spread)) do set_bone(s, name, r) end
end

function M.curl_value(side, id)
	local s = M.current
	if not s or s.creature then return 0 end
	return (M.finger_state(s, side, id))
end

function M.spread_value(side, id)
	local s = M.current
	if not s or s.creature then return 0 end
	return (select(2, M.finger_state(s, side, id)))
end

function M.set_curl(side, id, amount)
	local s = M.current
	if not s or s.creature then return end
	M.note("curl " .. side .. id)
	touch(s)
	local _, spread = M.finger_state(s, side, id)
	set_finger(s, side, id, amount, spread)
end

function M.set_spread(side, id, spread)
	local s = M.current
	if not s or s.creature then return end
	M.note("spread " .. side .. id)
	touch(s)
	local amount = M.finger_state(s, side, id)
	set_finger(s, side, id, amount, spread)
end

-- Bends and turns a finger so that the last joint comes nearest the target. from.away: the way the camera
-- looks, along which being off doesn't count.
function M.move_finger(s, node, from, target)
	local side, id = node.side, node.finger
	local up = from.bones[parent_of(s, node.chain[1])]
	local root = from.bones[node.chain[1]].p
	local k = V.length(V.sub(from.bones[node.chain[2]].p, root)) / V.length(pose.rest_place(node.chain[2]))
	local p2, p3 = pose.rest_place(node.chain[2]), pose.rest_place(node.chain[3])
	local function off(amount, spread)
		local turns = M.curl(side, id, amount, spread)
		local r1 = V.mul(up.r, turns[node.chain[1]])
		local at = V.add(root, V.rotate(r1, p2), k)
		at = V.add(at, V.rotate(V.mul(r1, turns[node.chain[2]]), p3), k)
		local d = V.sub(at, target)
		if from.away then d = V.add(d, from.away, -V.dot(d, from.away) * 0.95) end
		return V.dot(d, d)
	end
	if not from.finger then from.finger = { M.finger_state(s, side, id) } end
	local a, b = from.finger[1], from.finger[2]
	local best = off(a, b)
	local step_a, step_b = 0.3, 12
	for _ = 1, 9 do
		local again = true
		while again do
			again = false
			for _, t in ipairs({ { step_a, 0 }, { -step_a, 0 }, { 0, step_b }, { 0, -step_b } }) do
				local a2 = math.max(M.CURL_MIN, math.min(M.CURL_MAX, a + t[1]))
				local b2 = math.max(-M.SPREAD, math.min(M.SPREAD, b + t[2]))
				local d = off(a2, b2)
				if d < best - 1e-12 then best, a, b, again = d, a2, b2, true end
			end
		end
		step_a, step_b = step_a / 2, step_b / 2
	end
	from.finger = { a, b }
	set_finger(s, side, id, a, b)
end

function M.set_hand(side, preset)
	local s = M.current
	if not s or s.creature then return end
	M.note("hand " .. side)
	touch(s)
	for _, h in ipairs(M.HANDS) do
		if h.id == preset then
			for i, f in ipairs(M.FINGERS) do
				if h.curl then
					set_finger(s, side, f.id, h.curl[i], 0)
				else
					for j = 1, 3 do s.data.bones[finger_bone(side, f.id, j)] = nil end
				end
			end
		end
	end
	if M.on_change then M.on_change() end
end

-- The preset a hand is in, "game" with no finger posed, or "custom".
function M.hand_value(side)
	local s = M.current
	if not s or s.creature then return "game" end
	local bones, any = s.data.bones, false
	for _, f in ipairs(M.FINGERS) do for j = 1, 3 do any = any or bones[finger_bone(side, f.id, j)] ~= nil end end
	if not any then return "game" end
	for _, h in ipairs(M.HANDS) do
		local all = h.curl ~= nil
		for i, f in ipairs(M.FINGERS) do
			if all then
				for name, r in pairs(M.curl(side, f.id, h.curl[i])) do
					local b = bones[name]
					-- Within 3 degrees: a mirrored hand is a little off, as the two aren't quite alike.
					local d = b and math.abs(b.r[1] * r[1] + b.r[2] * r[2] + b.r[3] * r[3] + b.r[4] * r[4]) or 0
					if d < 0.99965 then all = false end
				end
			end
		end
		if all then return h.id end
	end
	return "custom"
end

-- ---- the whole pose -------------------------------------------------------------------------------------

function M.reset_part()
	local s, n = M.current, M.selected()
	if not (s and n) then return false end
	M.note()
	if n.kind == "place" then s.data.root = nil end
	local cape = n.set == "cape" and pose.read(s.unit, n.owns) or nil
	for _, name in ipairs(n.owns) do s.data.bones[name] = nil end
	-- A strip of the cape goes back to hanging straight, as the game's own can be anywhere.
	for name in pairs(cape or {}) do s.data.bones[name] = { r = pose.rest_turn(name), p = pose.rest_place(name) } end
	pose.hold(s.unit, s.data)
	return true
end

function M.reset_all()
	local s = M.current
	if not s then return false end
	if M.edited(s) then M.note() end
	put(s, pose.new())
	return true
end

-- A pose from data on the current Helldiver. The place it stands stays, unless the data has one.
function M.load(data)
	local s = M.current
	local clean = pose.clean(data)
	if not (s and clean) or s.creature then return false end
	M.note()
	if not clean.root then clean.root = s.data.root and pose.copy(s.data).root end
	put(s, clean)
	hold_cape(s)
	return true
end

-- side: nil flips the pose, "l" or "r" copies that side to the other.
function M.mirror(side)
	local s = M.current
	if not s or s.creature then return false end
	M.note()
	local data = pose.copy(s.data)
	data.bones = pose.mirror(pose.capture(s.unit).bones, side)
	put(s, data)
	return true
end

-- The cape swings free (true) or is held where it hangs now.
function M.loosen_cape(on)
	local s = M.current
	if not s or s.creature then return false end
	if on then
		M.note()
		s.loose = true
		for name in pairs(pose.CAPE) do s.data.bones[name] = nil end
		pose.hold(s.unit, s.data)
	else
		s.loose = false
		hold_cape(s)
	end
	return true
end

-- Lets every Helldiver go, as Photo Mode closes.
function M.stop()
	for unit in pairs(M.subjects) do pcall(pose.release, unit) end
	pcall(pose.release_all)
	M.subjects, M.order, M.current, M.person, M.drag, M.hover = {}, {}, nil, nil, nil, nil
	M.handles, M.feet = "body", true
end

-- ---- the mouse ------------------------------------------------------------------------------------------

-- The nodes with a handle now: those of the set picked, and the elbow or knee of a hand or foot in use.
function M.shown()
	local out = {}
	local s = M.current
	if not s or M.handles == "off" then return out end
	local sel = M.selected()
	for _, n in ipairs(M.nodes()) do
		if n.set == M.handles then
			local on = not n.with
			if n.with and sel and (sel == n or sel.id == n.with or (n.kind == "finger" and sel.kind == "finger" and sel.with == n.with)) then on = true end
			if on then out[#out + 1] = n end
		end
	end
	return out
end

local function at(p) return { x = p[1], y = p[2], z = p[3] } end

-- The handles on screen now: { { node, x, y } ... }. Fingers need room, and a creature's crowded handles
-- give way to the ones before them.
function M.placed(ctx)
	local out, s = {}, M.current
	local k = (ctx.screen_h and ctx.screen_h / 1080) or ctx.scale or 1
	local sel, room = M.selected(), {}
	for _, n in ipairs(M.shown()) do
		local p = M.place_of(s, n)
		local x, y, seen
		if p then x, y, seen = ctx.to_screen(at(p)) end
		local on = x ~= nil and seen ~= false
		if on and n.kind == "finger" then
			if room[n.side] == nil then
				local a, b = world(s.unit, finger_bone(n.side, "index", 1)), world(s.unit, finger_bone(n.side, "pinky", 1))
				-- As wide as it is from the front: a hand seen from the side is no farther away.
				local wide = a and b and V.length(V.sub(b.p, a.p)) or 0
				local eye = ctx.pose.position
				local right = V.dir(V.cross(V.sub(p, { eye.x, eye.y, eye.z }), { 0, 0, 1 })) or { 1, 0, 0 }
				local x2 = ctx.to_screen(at(V.add(p, right, wide)))
				room[n.side] = x2 ~= nil and math.abs(x2 - x) >= M.FINGER_ROOM * k
			end
			on = room[n.side] or n == sel
		elseif on and n.joint and n ~= sel then
			for _, o in ipairs(out) do
				if (o.x - x) ^ 2 + (o.y - y) ^ 2 < (M.CROWD * k) ^ 2 then on = false break end
			end
		end
		if on then out[#out + 1] = { node = n, x = x, y = y } end
	end
	return out
end

-- How far to go along directions u and v in the level for a mouse move of dx, dy pixels, seen from the
-- camera through to_screen.
function M.unproject(to_screen, p, u, v, dx, dy, step)
	step = step or 0.05
	local x0, y0 = to_screen(at(p))
	local x1, y1 = to_screen(at(V.add(p, u, step)))
	local x2, y2 = to_screen(at(V.add(p, v, step)))
	if not (x0 and x1 and x2) then return 0, 0 end
	local a, c, b, d = (x1 - x0) / step, (y1 - y0) / step, (x2 - x0) / step, (y2 - y0) / step
	local det = a * d - b * c
	-- Edge on, a flat move can't be told apart from a deep one.
	if math.abs(det) < 1e-3 * (a * a + b * b + c * c + d * d) + 1e-9 then return 0, 0 end
	return (dx * d - b * dy) / det, (a * dy - c * dx) / det
end

-- The rings of the picked node on screen: { { axis, dir, points = { x, y, near } ... } }.
function M.rings(ctx)
	local s, n = M.current, M.selected()
	if not (s and n) or n.set ~= M.handles or n.kind == "finger" then return {} end
	local c = M.place_of(s, n)
	local axes = c and M.axes_of(s, n)
	if not axes then return {} end
	local eye = ctx.pose.position
	local to_eye = V.sub({ eye.x, eye.y, eye.z }, c)
	local radius = math.max(0.12, V.length(to_eye) * M.RING_SHARE * math.min(1.6, math.tan(math.rad(ctx.pose.fov or 50) / 2) / 0.47))
	local out = {}
	for _, a in ipairs(M.AXES) do
		local d = axes[a.id]
		local u = V.dir(V.cross(d, math.abs(d[3]) < 0.9 and { 0, 0, 1 } or { 1, 0, 0 }))
		local v = V.cross(d, u)
		local ring = { axis = a, dir = d, centre = c, radius = radius, points = {} }
		for i = 0, M.RING_STEPS do
			local t = i / M.RING_STEPS * 2 * pi
			local off = V.add({ u[1] * math.cos(t), u[2] * math.cos(t), u[3] * math.cos(t) }, v, math.sin(t))
			local x, y, seen = ctx.to_screen(at(V.add(c, off, radius)))
			ring.points[#ring.points + 1] = { x = x, y = y, seen = x ~= nil and seen ~= false, near = V.dot(off, to_eye) >= -0.02 * V.length(to_eye), off = off }
		end
		out[#out + 1] = ring
	end
	return out
end

-- The ring under the mouse, and the point of it.
local function ring_at(ctx, m, scale)
	local best, best_d, best_i = nil, (M.RING_HIT * scale) ^ 2, nil
	for _, ring in ipairs(M.rings(ctx)) do
		for i = 1, #ring.points - 1 do
			local a, b = ring.points[i], ring.points[i + 1]
			if a.seen and b.seen and a.near then
				local dx, dy = b.x - a.x, b.y - a.y
				local l = dx * dx + dy * dy
				local t = l > 0 and math.max(0, math.min(1, ((m.x - a.x) * dx + (m.y - a.y) * dy) / l)) or 0
				local d = (m.x - a.x - t * dx) ^ 2 + (m.y - a.y - t * dy) ^ 2
				if d < best_d then best, best_d, best_i = ring, d, i end
			end
		end
	end
	return best, best_i
end

local function node_at(ctx, m, scale)
	local best, best_d = nil, (M.HIT * scale) ^ 2
	for _, o in ipairs(M.placed(ctx)) do
		local d = (o.x - m.x) ^ 2 + (o.y - m.y) ^ 2
		if d < best_d then best, best_d = o.node, d end
	end
	return best
end

-- The marker over another Helldiver's head.
function M.marker_of(s)
	if s.creature then
		local w, rig = world(s.unit, "root"), rig_of(s)
		return w and V.add(w.p, { 0, 0, rig and rig.size * 0.6 or 1 })
	end
	local w = world(s.unit, "head_tip") or world(s.unit, "root")
	return w and V.add(w.p, { 0, 0, 0.25 }) or nil
end

local LIMBS = { { "boss", "spine4" }, { "spine4", "head_tip" } }
for _, side in ipairs({ "l_", "r_" }) do
	for _, l in ipairs({ { "shoulder", "elbow" }, { "elbow", "wrist" }, { "thigh", "knee" }, { "knee", "foot" } }) do
		LIMBS[#LIMBS + 1] = { side .. l[1], side .. l[2] }
	end
end

-- Whether the mouse is on a character's body: how far that one is from the camera, or nil.
function M.under(ctx, s, m, reach_px)
	if not pose.alive(s.unit) then return nil end
	local root = world(s.unit, "root")
	local eye = ctx.pose.position
	local far = V.length(V.sub(root.p, { eye.x, eye.y, eye.z }))
	-- Only the ones the mouse is anywhere near are looked at closely.
	local size = s.creature and (s.rig and s.rig.size or 3) or 2
	local x, y, seen = ctx.to_screen(at(root.p))
	local _, top = ctx.to_screen(at(V.add(root.p, { 0, 0, 1 }, size)))
	if far > size and not (x and y and top and seen ~= false and (x - m.x) ^ 2 + (y - m.y) ^ 2 < (math.abs(top - y) * 1.5 + 60) ^ 2) then return nil end
	local rig = rig_of(s)
	if s.creature and not rig then return nil end
	local spot = {}
	local function place(name)
		if spot[name] == nil then
			local w = world(s.unit, name)
			local a, b, on
			if w then a, b, on = ctx.to_screen(at(w.p)) end
			spot[name] = a and on ~= false and { a, b } or false
		end
		return spot[name]
	end
	for _, l in ipairs(rig and rig.lines or LIMBS) do
		local a, b = place(l[1]), place(l[2])
		if a and b then
			local dx, dy = b[1] - a[1], b[2] - a[2]
			local len = dx * dx + dy * dy
			local t = len > 0 and math.max(0, math.min(1, ((m.x - a[1]) * dx + (m.y - a[2]) * dy) / len)) or 0
			if (m.x - a[1] - t * dx) ^ 2 + (m.y - a[2] - t * dy) ^ 2 < reach_px ^ 2 then return far end
		end
	end
	return nil
end

local function other_at(ctx, m, scale)
	for _, s in ipairs(M.order) do
		if s ~= M.current and not s.creature then
			local p = M.marker_of(s)
			local x, y, seen
			if p then x, y, seen = ctx.to_screen(at(p)) end
			if x and seen ~= false and math.abs(x - m.x) < 60 * scale and math.abs(y - m.y) < 14 * scale then return s end
		end
	end
	-- Or a click on the body: the nearest to the camera of those under the mouse.
	local best, near_d = nil, math.huge
	for _, s in ipairs(M.order) do
		if s ~= M.current then
			local d = M.under(ctx, s, m, M.BODY_HIT * scale)
			if d and d < near_d then best, near_d = s, d end
		end
	end
	return best
end

-- Once a frame while handles show. ctx: { pose (the camera's), to_screen, screen_h, over_panel, dt, slow,
-- mouse = { x, y, held, pressed, wheel } }. Answers true while the mouse is busy here.
function M.input(ctx)
	M.clock = M.clock + (ctx.dt or 0)
	local s, m = M.current, ctx.mouse
	if not (s and m) then return false end
	if not pose.alive(s.unit) then
		M.drag = nil
		return false
	end
	local scale = (ctx.screen_h or 1080) / 1080
	local d = M.drag
	if d then
		if not m.held then
			M.drag = nil
			if M.on_change then M.on_change() end
			return true
		end
		local slow = ctx.slow and 0.25 or 1
		local dx, dy = (m.x - d.x) * slow, (m.y - d.y) * slow
		d.x, d.y = m.x, m.y
		if not d.moved then
			if dx * dx + dy * dy < 1e-6 and (m.wheel or 0) == 0 then return true end
			d.moved = true
			M.note()
		end
		if d.ring then
			d.angle = d.angle + (dx * d.tx + dy * d.ty) / d.per
			M.turn(s, d.node, d.from, about(d.dir, d.angle))
			return true
		end
		local eye = ctx.pose.position
		local away = V.dir(V.sub(d.target, { eye.x, eye.y, eye.z })) or { 0, 1, 0 }
		if d.node.kind == "place" then
			local a, b = M.unproject(ctx.to_screen, d.target, { 1, 0, 0 }, { 0, 1, 0 }, dx, dy)
			local reach_of = math.max(1, V.length(V.sub(d.target, { eye.x, eye.y, eye.z })))
			-- Near the horizon a pixel is a long way: never more than a step at a time.
			local l = math.sqrt(a * a + b * b)
			local k = l > reach_of * 0.2 and reach_of * 0.2 / l or 1
			d.target = V.add(d.target, { a * k, b * k, (m.wheel or 0) * M.PUSH })
		else
			local right = V.dir(V.cross(away, { 0, 0, 1 })) or { 1, 0, 0 }
			local up = V.cross(right, away)
			local a, b = M.unproject(ctx.to_screen, d.target, right, up, dx, dy)
			d.target = V.add(V.add(V.add(d.target, right, a), up, b), away, (m.wheel or 0) * M.PUSH)
			d.from.away = away
		end
		M.move(s, d.node, d.from, d.target)
		return true
	end
	M.hover = nil
	if ctx.over_panel then return false end
	local node = node_at(ctx, m, scale)
	local ring, i = nil, nil
	if not (node and node ~= M.selected()) then ring, i = ring_at(ctx, m, scale) end
	if node and ring and node == M.selected() then ring = nil end
	local other = not node and not ring and other_at(ctx, m, scale) or nil
	M.hover = (ring and { ring = ring.axis.id }) or (node and { node = node.id }) or (other and { unit = other.unit }) or nil
	if not m.pressed then return false end
	if ring then
		local n = M.selected()
		local a, b = ring.points[i], ring.points[i + 1]
		local step = 2 * pi / M.RING_STEPS
		local tx, ty = (b.x - a.x) / step, (b.y - a.y) / step
		local per = math.sqrt(tx * tx + ty * ty)
		-- Seen edge on, a ring's point hardly moves on screen: the ring's size sets the pace then.
		local sx = ctx.to_screen(at(ring.centre))
		local r = math.max(30 * scale, sx and math.abs(per) or 30 * scale)
		M.drag = { node = n, ring = ring.axis.id, dir = ring.dir, from = start_of(s, n), angle = 0, tx = tx / math.max(1e-6, per), ty = ty / math.max(1e-6, per), per = r, x = m.x, y = m.y }
		return true
	end
	if node then
		local changed = s.selected ~= node.id
		s.selected = node.id
		local from = start_of(s, node)
		local target = M.place_of(s, node)
		if node.kind == "cape" then
			from.hem = target
			local sum = { 0, 0, 0 }
			for _, n in ipairs(node.tops) do sum = V.add(sum, from.bones[n].p, 1 / #node.tops) end
			from.pivot = sum
		end
		M.drag = { node = node, from = from, target = target, x = m.x, y = m.y }
		if changed and M.on_change then M.on_change() end
		return true
	end
	if other then
		M.pick(other.unit)
		if M.on_change then M.on_change() end
		return true
	end
	-- A click beside everything lets go of the part, and the rings go away.
	if s.selected then
		s.selected = nil
		if M.on_change then M.on_change() end
	end
	return false
end

-- ---- drawing --------------------------------------------------------------------------------------------

local WHITE, GOLD, DARK = { 236, 235, 231, 235 }, { 240, 180, 41, 255 }, { 0, 0, 0, 170 }

local function disc(kit, x, y, r, c)
	local points = {}
	for i = 0, 15 do
		points[#points + 1] = x + r * math.cos(-i / 16 * 2 * pi)
		points[#points + 1] = y + r * math.sin(-i / 16 * 2 * pi)
	end
	kit:poly(points, c)
end

local function line(kit, ax, ay, bx, by, width, c)
	local dx, dy = bx - ax, by - ay
	local len = math.max(1e-3, math.sqrt(dx * dx + dy * dy))
	local nx, ny = -dy / len * width / 2, dx / len * width / 2
	kit:poly({ ax + nx, ay + ny, bx + nx, by + ny, bx - nx, by - ny, ax - nx, ay - ny }, c)
end

local function label(kit, text, x, y, size, c)
	local style = { font = "ui", size = size, color = c }
	kit:layer(648)
	kit:text(text, x + 1, y - 1, { font = "ui", size = size, color = DARK })
	kit:layer(649)
	kit:text(text, x, y, style)
end

-- ctx: { to_screen, pose, scale }.
function M.draw(kit, ctx)
	local s = M.current
	if not (kit and s) or M.handles == "off" or not pose.alive(s.unit) then return end
	local k = ctx.scale or 1
	local sel, hover, drag = M.selected(), M.hover or {}, M.drag
	-- While something is dragged, only that shows.
	if not (drag and not drag.ring) then
		for _, ring in ipairs(M.rings(ctx)) do
			local id = ring.axis.id
			local on = (drag and drag.ring == id) or (not drag and hover.ring == id)
			if not drag or on then
				local c = ring.axis.color
				for i = 1, #ring.points - 1 do
					local a, b = ring.points[i], ring.points[i + 1]
					if a.seen and b.seen and (a.near or on) then
						kit:layer(a.near and 644 or 643)
						line(kit, a.x, a.y, b.x, b.y, (on and 3 or 2) * k, { c[1], c[2], c[3], a.near and (on and 255 or 200) or 70 })
					end
				end
			end
		end
	end
	for _, o in ipairs(M.placed(ctx)) do
		local n, x, y = o.node, o.x, o.y
		local on = n == sel
		local hot = hover.node == n.id or (drag and drag.node == n)
		if not (drag and not hot) then
			local r = (hot and 8 or on and 7 or (n.with or n.joint) and 4.5 or 6) * k
			kit:layer(646)
			disc(kit, x, y, r + 1.5 * k, DARK)
			kit:layer(647)
			disc(kit, x, y, r, on and GOLD or WHITE)
			if (hot or on) and not n.joint then
				local size = math.floor(16 * k)
				local w = kit:measure(n.label, { font = "ui", size = size })
				kit:layer(645)
				kit:rect(x + r + 6 * k, y - 11 * k, w + 12 * k, 22 * k, { 21, 23, 25, 190 })
				label(kit, n.label, x + r + 12 * k, y - 6 * k, size, on and GOLD or WHITE)
			end
		end
	end
	if not drag then
		for _, o in ipairs(M.order) do
			-- A name over everyone would fill the screen in a fight: other characters show it under the mouse.
			local p = o ~= s and (not o.creature or hover.unit == o.unit) and M.marker_of(o)
			if p then
				local x, y, seen = ctx.to_screen(at(p))
				if x and seen ~= false then
					local size = math.floor(16 * k)
					local w = kit:measure(o.name, { font = "ui", size = size })
					local hot = hover.unit == o.unit
					kit:layer(646)
					kit:rect(x - w / 2 - 8 * k, y - 11 * k, w + 16 * k, 22 * k, { 21, 23, 25, hot and 240 or 190 })
					label(kit, o.name, x - w / 2, y - 6 * k, size, hot and GOLD or WHITE)
				end
			end
		end
	end
end

return M
