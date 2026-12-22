-- A Helldiver's pose as plain data: read it off a unit, hold a unit in it, mirror it, write it as text
-- and read it back. Needs only the engine (Unit, Quaternion, Vector3, World) and a way to hook it, so any
-- mod can carry a copy of this file.
--
-- The data:
--   { version = 1,
--     bones = { l_elbow = { r = { x, y, z, w } }, boss = { r = { ... }, p = { x, y, z } }, ... },
--     root = { p = { x, y, z }, r = { x, y, z, w }, size = 1 } }
-- bones: each bone's rotation in the space of the bone it hangs from, a unit quaternion, and for some
--   also the place there, in metres. A bone left out keeps the game's animation, so a pose can hold one
--   arm and leave the rest moving.
-- root: optional. How far the whole Helldiver is moved and turned from where the game has it, in the
--   Helldiver's own axes (x right, y forward, z up), and the size, 1 being the game's.
-- Bone names are the Helldiver's: M.NAMES. "boss" carries the whole body over the feet. On any other
--   character a bone is "#" and its number in the unit, which fits only the same kind of character.
--
-- How: the game writes every animated bone each frame, in a stopped game too, so a pose is written each
-- frame between the animation and the scene update (M.install). The physics moves the cape, and leaves it alone
-- while a pose holds the cape's bones. Only this machine's picture changes: the
-- game keeps its own place for the Helldiver, and other players see nothing of it.
local M = { VERSION = 1, held = {} }

local function g(name) return rawget(_G, name) end

-- ---- the skeleton at rest: name, parent's number, place (3) and rotation (4) in the model's space -----

local RIG = [[
root 0 0 0 0 0 0 0 1
boss 1 0 -0.0235 1.13 0.11327 -0.69798 -0.11327 0.69798
hips 2 0 -0.0202 1.096 -0.01416 0.25492 -0.05364 0.96537
spine1 2 -0 -0.033 1.159 0.08526 -0.70195 -0.08526 0.70195
l_hip_attach 3 0.1482 -0 1.092 0 -0 0 1
l_thigh 3 0.1183 -0.0298 1.014 -0.10646 0.66886 0.11003 0.72745
r_hip_attach 3 -0.158 -0 1.083 0 -0 0 1
r_thigh 3 -0.1183 -0.0298 1.014 0.10057 0.7277 -0.10479 0.67034
spine2 4 -0 -0.0476 1.319 -0.25257 -0.66046 0.25257 0.66046
l_knee 6 0.1597 -0.0268 0.505 -0.02471 0.6781 0.18535 0.71078
r_knee 8 -0.1597 -0.0268 0.505 0.18026 0.71094 -0.01937 0.67948
spine3 9 -0 0.066 1.473 0.09149 -0.70116 -0.09149 0.70116
l_back_attach1 12 0.1064 0.1254 1.641 -0 -0 -0 1
l_back_attach2 12 0.1013 0.1254 1.533 -0 -0 -0 1
l_foot 10 0.1642 0.0608 0.1344 -0.15111 0.65085 -0.16827 0.72474
r_back_attach1 12 -0.1017 0.1254 1.637 -0 -0 -0 1
r_back_attach2 12 -0.0889 0.1254 1.53 -0 -0 -0 1
r_foot 11 -0.1642 0.0608 0.1344 0.00162 -0.03251 0.13762 -0.98995
spine4 12 -0 0.0523 1.587 0.05653 -0.70484 -0.05653 0.70484
l_back_cape_ragdoll1 19 0.0716 0.1805 1.618 0.34453 0.61749 0.34453 0.61749
l_ball 15 0.1775 -0.0002 0.0108 -0.48841 0.51133 -0.4884 0.51133
l_cape_ragdoll1 19 0.1583 0.1568 1.617 0 0.43319 0 0.9013
l_shoulder 19 0.2124 0.0545 1.551 0.02232 0.43117 0.04663 0.90079
neck 19 0 0.0248 1.682 0.12444 -0.69607 -0.12444 0.69607
r_back_cape_ragdoll1 19 -0.0716 0.1805 1.618 0.61749 -0.34453 0.61749 -0.34453
r_ball 18 -0.1775 -0.0002 0.0108 0.48841 -0.51133 0.48841 -0.51133
r_cape_ragdoll1 19 -0.1583 0.1568 1.617 0.9013 -0 0.43319 -0
r_shoulder 19 -0.2124 0.0545 1.551 0.02232 0.43117 0.04663 0.90079
head 24 0 -0 1.75 0 -0.70711 -0 0.70711
l_back_cape_ragdoll2 20 0.1042 0.2229 1.577 0.0778 0.70281 0.0778 0.70281
l_cape_ragdoll2 22 0.1983 0.1578 1.583 0 0.61983 0 0.78474
l_elbow 23 0.3716 0.0808 1.353 -0.07505 0.35669 -0.19174 0.91125
l_toe 21 0.1775 -0.1706 0.003 1e-05 0 0 1
r_back_cape_ragdoll2 25 -0.1042 0.2229 1.577 0.70281 -0.0778 0.70281 -0.0778
r_cape_ragdoll2 27 -0.1983 0.1578 1.583 0.78474 -0 0.61983 -0
r_elbow 28 -0.3716 0.0808 1.353 -0.07505 0.35669 -0.19174 0.91125
r_toe 26 -0.1775 -0.1707 0.003 -0 -0 -0 -1
aim 29 0 -0.1364 1.75 -0.00143 -0.70711 0.00143 0.70711
head_tip 29 0 -0 1.984 0 0 -0 1
jaw 29 -0 -0.0246 1.795 -0.33087 0.62492 -0.33087 0.62492
l_back_cape_ragdoll4 30 0.1508 0.2905 1.23 0.01624 0.70692 0.01624 0.70692
l_cape_ragdoll4 31 0.2688 0.17 1.238 0 0.64605 0 0.76329
l_wrist 32 0.5608 -0.0326 1.178 -0.0735 0.32468 -0.2082 0.91969
r_back_cape_ragdoll4 34 -0.1508 0.2905 1.23 0.70692 -0.01624 0.70692 -0.01624
r_cape_ragdoll4 35 -0.2688 0.17 1.238 0.76329 -0 0.64605 -0
r_wrist 36 -0.5608 -0.0326 1.178 -0.0735 0.32468 -0.2082 0.91969
jaw_tip 40 -0 -0.1222 1.729 0.00143 0.70711 -0.00143 -0.70711
l_back_cape_ragdoll5 41 0.1744 0.3468 0.8444 0.06515 0.7041 0.06515 0.7041
l_cape_ragdoll5 42 0.3407 0.1669 0.8506 0 0.64255 0 0.76624
l_finger_index1 43 0.6436 -0.1274 1.102 0.00612 0.41384 -0.23258 0.88011
l_finger_middle1 43 0.6575 -0.0919 1.1 -0.03993 0.39345 -0.14456 0.90703
l_finger_pinky1 43 0.6757 -0.0229 1.085 -0.07312 0.46308 0.06084 0.8812
l_finger_ring1 43 0.6738 -0.0575 1.09 -0.05217 0.41519 -0.06532 0.90588
l_finger_thumb_1 43 0.55 -0.0886 1.121 -0.18324 0.67009 -0.18973 0.69384
l_hand_attach 43 0.6115 -0.0581 1.098 0.32151 0.5113 -0.78019 0.16278
r_back_cape_ragdoll5 44 -0.1744 0.3468 0.8444 0.7041 -0.06515 0.7041 -0.06515
r_cape_ragdoll5 45 -0.3407 0.1669 0.8506 0.76624 -0 0.64255 -0
r_finger_index1 46 -0.6436 -0.1274 1.102 -0.09234 0.43726 -0.18484 0.87528
r_finger_middle1 46 -0.6575 -0.0919 1.1 -0.05953 0.39648 -0.13602 0.90596
r_finger_pinky1 46 -0.6757 -0.0229 1.085 0.00922 0.46673 0.01747 0.88418
r_finger_ring1 46 -0.6738 -0.0575 1.09 -0.03367 0.41377 -0.07378 0.90676
r_finger_thumb_1 46 -0.55 -0.0886 1.121 -0.18324 0.67009 -0.18973 0.69384
r_hand_attach 46 -0.6115 -0.0581 1.098 0.37572 -0.53851 0.74701 0.10403
l_finger_index2 50 0.6776 -0.1525 1.057 0.03201 0.38909 -0.22791 0.89199
l_finger_middle2 51 0.6993 -0.1109 1.055 -0.06458 0.47004 -0.17752 0.8622
l_finger_pinky2 52 0.6946 -0.0216 1.057 -0.14764 0.46587 -0.0768 0.86907
l_finger_ring2 53 0.7078 -0.066 1.051 -0.12249 0.46142 -0.11406 0.87125
l_finger_thumb_2 54 0.5522 -0.1271 1.056 0.06847 0.34814 -0.26212 0.89744
r_finger_index2 58 -0.6776 -0.1525 1.057 -0.08085 0.41871 -0.17149 0.88811
r_finger_middle2 59 -0.6993 -0.1109 1.055 -0.09178 0.47328 -0.1668 0.8601
r_finger_pinky2 60 -0.6946 -0.0216 1.057 -0.0659 0.48241 -0.11822 0.86543
r_finger_ring2 61 -0.7078 -0.066 1.051 -0.07212 0.45715 -0.13814 0.87563
r_finger_thumb_2 62 -0.5522 -0.1271 1.056 -0.08602 0.38784 -0.19872 0.89593
l_finger_index3 64 0.6994 -0.1665 1.031 0.03383 0.31135 -0.26626 0.91161
l_finger_middle3 65 0.7228 -0.1282 1.018 -0.05458 0.71129 0.08376 -0.69575
l_finger_pinky3 66 0.7122 -0.0302 1.032 -0.14818 0.31883 -0.14912 0.9242
l_finger_ring3 67 0.7331 -0.0803 1.015 -0.12264 0.34285 -0.1724 0.91525
l_finger_thumb_3 68 0.5808 -0.1466 1.026 0.07613 0.29878 -0.272 0.91156
r_finger_index3 69 -0.6993 -0.1662 1.031 -0.07511 0.34005 -0.20217 0.91534
r_finger_middle3 70 -0.7228 -0.1286 1.018 -0.05653 0.70484 0.05653 -0.70484
r_finger_pinky3 71 -0.7107 -0.0301 1.031 -0.07511 0.34005 -0.20217 0.91534
r_finger_ring3 72 -0.7329 -0.0801 1.015 -0.07511 0.34005 -0.20217 0.91534
r_finger_thumb_3 73 -0.5808 -0.1466 1.026 -0.07511 0.34005 -0.20217 0.91534
]]

M.NAMES, M.REST, M.CAPE = {}, {}, {}
for line in RIG:gmatch("[^\n]+") do
	local w = {}
	for x in line:gmatch("%S+") do w[#w + 1] = x end
	local n = {}
	for i = 2, #w do n[i - 1] = tonumber(w[i]) end
	local name = w[1]
	M.NAMES[#M.NAMES + 1] = name
	M.REST[name] = { name = name, parent = M.NAMES[n[1]], p = { n[2], n[3], n[4] }, r = { n[5], n[6], n[7], n[8] } }
	if name:find("cape", 1, true) then M.CAPE[name] = true end
end

-- ---- quaternions { x, y, z, w } and vectors { x, y, z } ------------------------------------------------

function M.mul(a, b)
	return { a[4] * b[1] + a[1] * b[4] + a[2] * b[3] - a[3] * b[2], a[4] * b[2] - a[1] * b[3] + a[2] * b[4] + a[3] * b[1],
		a[4] * b[3] + a[1] * b[2] - a[2] * b[1] + a[3] * b[4], a[4] * b[4] - a[1] * b[1] - a[2] * b[2] - a[3] * b[3] }
end

function M.inv(q) return { -q[1], -q[2], -q[3], q[4] } end

function M.unit(q)
	local l = math.sqrt(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2)
	if l < 1e-9 then return { 0, 0, 0, 1 } end
	return { q[1] / l, q[2] / l, q[3] / l, q[4] / l }
end

function M.rotate(q, v)
	local r = M.mul(M.mul(q, { v[1], v[2], v[3], 0 }), M.inv(q))
	return { r[1], r[2], r[3] }
end

function M.add(a, b, s) s = s or 1 return { a[1] + b[1] * s, a[2] + b[2] * s, a[3] + b[3] * s } end
function M.sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
function M.dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
function M.cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
function M.length(a) return math.sqrt(M.dot(a, a)) end

-- The direction, or nil for no length.
function M.dir(a)
	local l = M.length(a)
	if l < 1e-6 then return nil end
	return { a[1] / l, a[2] / l, a[3] / l }
end

-- The rotation with these three directions as x, y and z.
function M.from_axes(x, y, z)
	local m00, m11, m22 = x[1], y[2], z[3]
	local t = m00 + m11 + m22
	if t > 0 then
		local s = math.sqrt(t + 1) * 2
		return M.unit({ (y[3] - z[2]) / s, (z[1] - x[3]) / s, (x[2] - y[1]) / s, s / 4 })
	elseif m00 > m11 and m00 > m22 then
		local s = math.sqrt(1 + m00 - m11 - m22) * 2
		return M.unit({ s / 4, (y[1] + x[2]) / s, (z[1] + x[3]) / s, (y[3] - z[2]) / s })
	elseif m11 > m22 then
		local s = math.sqrt(1 + m11 - m00 - m22) * 2
		return M.unit({ (y[1] + x[2]) / s, s / 4, (z[2] + y[3]) / s, (z[1] - x[3]) / s })
	end
	local s = math.sqrt(1 + m22 - m00 - m11) * 2
	return M.unit({ (z[1] + x[3]) / s, (z[2] + y[3]) / s, s / 4, (x[2] - y[1]) / s })
end

-- The turn by an angle in radians about a direction.
function M.about(axis, angle)
	local s = math.sin(angle / 2)
	return { axis[1] * s, axis[2] * s, axis[3] * s, math.cos(angle / 2) }
end

-- The shortest turn that takes direction a to direction b.
function M.between(a, b)
	local d = M.dot(a, b)
	if d < -0.99999 then
		local side = M.dir(M.cross(a, { 1, 0, 0 })) or M.dir(M.cross(a, { 0, 1, 0 }))
		return M.about(side, math.pi)
	end
	local c = M.cross(a, b)
	return M.unit({ c[1], c[2], c[3], 1 + d })
end

-- A share of a turn, from 0 (none) to 1 (all of it).
function M.share(q, t)
	if q[4] < 0 then q = { -q[1], -q[2], -q[3], -q[4] } end
	local angle = 2 * math.acos(math.max(-1, math.min(1, q[4])))
	local axis = M.dir(q)
	if not axis or angle < 1e-6 then return { 0, 0, 0, 1 } end
	return M.about(axis, angle * t)
end

-- A bone's place at rest, in the space of the bone it hangs from.
function M.rest_place(name)
	local b = M.REST[name]
	local up = b and b.parent and M.REST[b.parent]
	if not up then return { 0, 0, 0 } end
	return M.rotate(M.inv(up.r), M.sub(b.p, up.p))
end

-- A bone's rotation at rest, in the space of the bone it hangs from.
function M.rest_turn(name)
	local b = M.REST[name]
	local up = b and b.parent and M.REST[b.parent]
	if not up then return { 0, 0, 0, 1 } end
	return M.unit(M.mul(M.inv(up.r), b.r))
end

-- ---- the data -----------------------------------------------------------------------------------------

function M.new() return { version = M.VERSION, bones = {} } end

local function list_of(t, n)
	if type(t) ~= "table" then return nil end
	local out = {}
	for i = 1, n do
		local v = t[i]
		if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
		out[i] = v
	end
	return out
end

-- A copy with only what a pose holds, every number checked and every rotation made a unit one; nil and
-- the reason for anything that isn't a pose. Bones the Helldiver doesn't have are left out, and with
-- numbered, those called by a number stay in.
function M.clean(data, numbered)
	if type(data) ~= "table" or type(data.bones) ~= "table" then return nil, "not_a_pose" end
	if data.version ~= nil and (type(data.version) ~= "number" or data.version > M.VERSION) then return nil, "newer_version" end
	local out = M.new()
	for name, b in pairs(data.bones) do
		if type(b) == "table" and (M.REST[name] or numbered and tostring(name):find("^#%d+$")) then
			local r, p = list_of(b.r, 4), list_of(b.p, 3)
			if r then out.bones[name] = { r = M.unit(r), p = p } end
		end
	end
	if type(data.root) == "table" then
		local r = list_of(data.root.r, 4)
		local size = data.root.size
		out.root = { p = list_of(data.root.p, 3) or { 0, 0, 0 }, r = r and M.unit(r) or { 0, 0, 0, 1 },
			size = type(size) == "number" and size > 0 and size < 100 and size or 1 }
	end
	return out
end

function M.copy(data) return M.clean(data, true) end

-- ---- on a unit ----------------------------------------------------------------------------------------

local function elements(q)
	local x, y, z, w = g("Quaternion").to_elements(q)
	return { x, y, z, w }
end

local function place_of(v) return { v.x, v.y, v.z } end

function M.alive(unit)
	local ok, alive = pcall(g("Unit").alive, unit)
	return ok and alive == true
end

-- A bone's node in a unit, or nil.
function M.node(unit, name)
	local U = g("Unit")
	local number = tonumber(name:match("^#(%d+)$"))
	if number then return number < U.num_scene_graph_items(unit) and number or nil end
	if U.has_node and not U.has_node(unit, name) then return nil end
	local ok, i = pcall(U.node, unit, name)
	return ok and i or nil
end

-- What a unit's bones are at now: { name = { r, p } } for the names, or for all of them. Of the bones'
-- places only the body's and the cape's are kept, the rest never change; the cape's are the ones at rest,
-- as the game stretches a cape it moves.
function M.read(unit, names)
	local U = g("Unit")
	local out = {}
	for _, name in ipairs(names or M.NAMES) do
		local i = name ~= "root" and M.node(unit, name)
		if i then
			local b = { r = elements(U.local_rotation(unit, i)) }
			if name == "boss" then b.p = place_of(U.local_position(unit, i)) end
			if M.CAPE[name] then b.p = M.rest_place(name) end
			out[name] = b
		end
	end
	return out
end

-- The whole pose a unit is in, as data.
function M.capture(unit)
	local held = M.held[unit]
	local data = M.new()
	data.bones = M.read(unit)
	if held and held.data.root then data.root = M.clean(held.data).root end
	return data
end

-- Holds a unit in a pose until M.release. The data is read each frame, so changing it changes the pose.
-- Answers the hold: { unit, data, was, base, hidden }. was: the bones as the game had them before.
function M.hold(unit, data)
	local h = M.held[unit]
	if h then
		h.data = data
		return h
	end
	local U = g("Unit")
	local s = U.local_scale(unit, 0)
	-- One hidden by shrinking it is as big as any other once it shows.
	if s.x < 0.01 then s = { x = 1, y = 1, z = 1 } end
	h = { unit = unit, data = data, was = {}, nodes = {}, hidden = false,
		base = { p = place_of(U.local_position(unit, 0)), r = elements(U.local_rotation(unit, 0)), s = place_of(s) } }
	M.held[unit] = h
	return h
end

-- Where the whole unit goes: place, rotation and scale, from where the game has it and the data's root.
function M.root_of(base, root)
	if not root then return base.p, base.r, base.s end
	local size = root.size or 1
	return M.add(base.p, M.rotate(base.r, root.p or { 0, 0, 0 })), M.unit(M.mul(base.r, root.r or { 0, 0, 0, 1 })),
		{ base.s[1] * size, base.s[2] * size, base.s[3] * size }
end

-- The cape's lower bones are moved by the physics after the scene update, so while the cape is held the
-- physics lets them go: their actors turn kinematic, and turn back after. on: hold.
local function hold_cape(h, on)
	local U, A = g("Unit"), g("Actor")
	if on == (h.cape ~= nil) or not (A and U.num_actors) then return end
	if not on then
		for _, i in ipairs(h.cape) do
			local a = U.actor(h.unit, i)
			if a then A.set_kinematic(a, false) end
		end
		h.cape = nil
		return
	end
	local nodes = {}
	for name in pairs(M.CAPE) do
		local i = M.node(h.unit, name)
		if i then nodes[i] = true end
	end
	h.cape = {}
	for i = 0, U.num_actors(h.unit) - 1 do
		local a = U.actor(h.unit, i)
		if a and A.is_dynamic(a) and not A.is_kinematic(a) and nodes[A.node(a)] then
			A.set_kinematic(a, true)
			h.cape[#h.cape + 1] = i
		end
	end
end

local function write(h)
	local U, Q, V3 = g("Unit"), g("Quaternion"), g("Vector3")
	local unit = h.unit
	local cape = false
	for name in pairs(M.CAPE) do cape = cape or h.data.bones[name] ~= nil end
	hold_cape(h, cape)
	for name, b in pairs(h.data.bones) do
		local i = h.nodes[name]
		if i == nil then
			i = M.node(unit, name) or false
			h.nodes[name] = i
		end
		if i then
			if not h.was[name] then
				h.was[name] = { r = elements(U.local_rotation(unit, i)), p = place_of(U.local_position(unit, i)) }
			end
			U.set_local_rotation(unit, i, Q.from_elements(b.r[1], b.r[2], b.r[3], b.r[4]))
			if b.p then U.set_local_position(unit, i, V3(b.p[1], b.p[2], b.p[3])) end
		end
	end
	-- A bone taken out of the data goes back once; the game's animation has it from then on.
	for name, w in pairs(h.was) do
		if not h.data.bones[name] then
			local i = h.nodes[name]
			U.set_local_rotation(unit, i, Q.from_elements(w.r[1], w.r[2], w.r[3], w.r[4]))
			U.set_local_position(unit, i, V3(w.p[1], w.p[2], w.p[3]))
			h.was[name] = nil
		end
	end
	local root = h.data.root
	if root or h.rooted then
		local p, r, s = M.root_of(h.base, root)
		U.set_local_position(unit, 0, V3(p[1], p[2], p[3]))
		U.set_local_rotation(unit, 0, Q.from_elements(r[1], r[2], r[3], r[4]))
		-- A unit hidden by shrinking it (h.hidden) keeps the size that hides it.
		if not h.hidden then U.set_local_scale(unit, 0, V3(s[1], s[2], s[3])) end
		h.rooted = root ~= nil
	end
end

-- Writes every held pose. M.install calls it at the right moment.
function M.apply()
	for unit, h in pairs(M.held) do
		if M.alive(unit) then
			local ok, err = pcall(write, h)
			if not ok and not h.failed then
				h.failed = true
				if M.log then M.log("pose: " .. tostring(err)) end
			end
		else
			M.held[unit] = nil
		end
	end
end

-- Lets a unit go: every bone and the place as they were.
function M.release(unit)
	local h = M.held[unit]
	if not h then return false end
	M.held[unit] = nil
	if not M.alive(unit) then return false end
	h.data = M.new()
	return (pcall(write, h))
end

function M.release_all()
	for unit in pairs(M.held) do M.release(unit) end
	M.held = {}
end

-- Puts the poses into the engine's frame. hook(class, method, fn): obsidian.hook. Missions update the
-- animation and the scene in two calls, and the poses go before the second. The ship and the menus update
-- a world in one call, which is made in two while a pose is held.
function M.install(hook)
	hook("World", "update_scene", function(original, world, ...)
		if next(M.held) then M.apply() end
		return original(world, ...)
	end)
	hook("World", "update", function(original, world, dt, ...)
		if not next(M.held) then return original(world, dt, ...) end
		local W = g("World")
		W.update_animations(world, dt)
		return W.update_scene(world, dt)
	end)
end

-- ---- the left and right sides -------------------------------------------------------------------------

-- The bone on the other side, or the same one for the spine and the head.
function M.other(name)
	local side = name:sub(1, 2)
	if side == "l_" then return "r_" .. name:sub(3) end
	if side == "r_" then return "l_" .. name:sub(3) end
	return name
end

local function flip(q) return { q[1], -q[2], -q[3], q[4] } end

-- The bones' rotations in the model's space, from their rotations in each other's. A bone left out is at
-- rest there.
function M.model(bones)
	local out = { root = { 0, 0, 0, 1 } }
	for _, name in ipairs(M.NAMES) do
		local parent = M.REST[name].parent
		if parent then
			out[name] = M.unit(M.mul(out[parent], bones[name] and bones[name].r or M.rest_turn(name)))
		end
	end
	return out
end

-- The bones with left and right swapped, as in a mirror (side nil), or with one side copied to the other:
-- side "l" takes the left side to the right, "r" the right to the left, and the spine stays. The skeleton
-- at rest is the same on both sides, and what each bone's own axes are there tells how to turn the other.
function M.mirror(bones, side)
	local model = M.model(bones)
	local want = {}
	for _, name in ipairs(M.NAMES) do
		local from = M.other(name)
		local copied = side == nil or from:sub(1, 2) == side .. "_"
		if side and from == name then copied = false end
		-- What hangs from the hands, the hips and the back stays on it as it was.
		if name:find("attach", 1, true) then copied = false end
		if copied then
			local c = M.mul(M.inv(flip(M.REST[from].r)), M.REST[name].r)
			want[name] = M.unit(M.mul(flip(model[from]), c))
		end
	end
	local out, now = {}, { root = { 0, 0, 0, 1 } }
	for _, name in ipairs(M.NAMES) do
		local parent = M.REST[name].parent
		if parent then
			local b = bones[name]
			if want[name] and bones[M.other(name)] then
				now[name] = want[name]
				local from = bones[M.other(name)]
				local p = from.p and { -from.p[1], from.p[2], from.p[3] }
				-- Only the body's place is in the model's space; a cape's is the one at rest.
				if p and M.CAPE[name] then p = M.rest_place(name) end
				out[name] = { r = M.unit(M.mul(M.inv(now[parent]), want[name])), p = p }
			else
				now[name] = M.unit(M.mul(now[parent], b and b.r or M.rest_turn(name)))
				if b then out[name] = { r = { b.r[1], b.r[2], b.r[3], b.r[4] }, p = b.p } end
			end
		end
	end
	return out
end

-- ---- text ---------------------------------------------------------------------------------------------

local function number_text(v)
	local s = string.format("%.5f", v):gsub("0+$", ""):gsub("%.$", "")
	return s == "-0" and "0" or s
end

local function numbers(t)
	local out = {}
	for i, v in ipairs(t) do out[i] = number_text(v) end
	return "{ " .. table.concat(out, ", ") .. " }"
end

-- The pose as a Lua module's text, "return { version = 1, ... }", which a mod loads as it is.
function M.encode(data)
	local lines = { "return { version = " .. M.VERSION .. "," }
	if data.root then
		lines[#lines + 1] = string.format("\troot = { p = %s, r = %s, size = %s },", numbers(data.root.p), numbers(data.root.r), number_text(data.root.size or 1))
	end
	lines[#lines + 1] = "\tbones = {"
	for _, name in ipairs(M.NAMES) do
		local b = data.bones[name]
		if b then
			lines[#lines + 1] = "\t\t" .. name .. " = { r = " .. numbers(b.r) .. (b.p and (", p = " .. numbers(b.p)) or "") .. " },"
		end
	end
	lines[#lines + 1] = "\t},"
	lines[#lines + 1] = "}"
	return table.concat(lines, "\n") .. "\n"
end

-- Reads M.encode's text back, by reading it and never by running it. Answers nil and a reason for
-- anything else.
function M.decode(text)
	if type(text) ~= "string" or #text > 200000 then return nil, "not_a_pose" end
	local at = 1
	local function skip()
		while true do
			at = text:match("^%s*()", at)
			local after = text:match("^%-%-[^\n]*()", at)
			if not after then return end
			at = after
		end
	end
	local value
	local function take(pattern)
		skip()
		local got, after = text:match("^(" .. pattern .. ")()", at)
		if got then at = after end
		return got
	end
	local function read_table(depth)
		local out, n = {}, 0
		if depth > 4 then error("deep") end
		while not take("}") do
			local key = nil
			skip()
			local name, after = text:match("^([%a_][%w_]*)%s*=()", at)
			if name then key, at = name, after end
			local v = value(depth + 1)
			if key then out[key] = v else n = n + 1 out[n] = v end
			if not take("[,;]") then
				if not take("}") then error("end") end
				break
			end
		end
		return out
	end
	function value(depth)
		if take("{") then return read_table(depth) end
		local n = take("%-?%d[%d%.eE%+%-]*") or take("%-?%.%d+")
		if n and tonumber(n) then return tonumber(n) end
		error("value")
	end
	local ok, got = pcall(function()
		take("return")
		return value(0)
	end)
	if not ok then return nil, "not_a_pose" end
	return M.clean(got)
end

return M
