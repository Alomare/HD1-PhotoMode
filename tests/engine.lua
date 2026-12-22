-- An engine of plain numbers: a unit is a table of nodes with a local place, rotation and scale.
return function()
	local pose = obsidian.module("src/pose")
	local index = {}
	for i, n in ipairs(pose.NAMES) do index[n] = i - 1 end
	local unit = { alive = true, nodes = {} }
	for i, n in ipairs(pose.NAMES) do unit.nodes[i - 1] = { p = pose.rest_place(n), r = pose.rest_turn(n), s = { 1, 1, 1 } } end
	local function v3(t) return { x = t[1], y = t[2], z = t[3] } end
	rawset(_G, "Vector3", function(x, y, z) return { x = x, y = y, z = z } end)
	rawset(_G, "Quaternion", { to_elements = function(q) return q[1], q[2], q[3], q[4] end, from_elements = function(x, y, z, w) return { x, y, z, w } end })
	-- A node's place and rotation in the level: the root's size reaches every node under it.
	local function world(u, i)
		local n = u.nodes[i]
		-- u.up: the parents of a unit that isn't a Helldiver.
		local parent = not u.up and pose.REST[pose.NAMES[i + 1]].parent
		local over = u.up and u.up[i] or parent and index[parent]
		if not over then return n.p, n.r, n.s[1] end
		local p, r, s = world(u, over)
		return pose.add(p, pose.rotate(r, n.p), s), pose.unit(pose.mul(r, n.r)), s
	end
	pose.world_in_test = world
	unit.world = function(name) local p, r = world(unit, index[name]) return p, r end
	-- One actor on a cape bone that the physics moves, and one on a bone that follows the animation.
	unit.actors = { [0] = { node = index.l_cape_ragdoll4, kinematic = false }, [1] = { node = index.spine4, kinematic = true } }
	rawset(_G, "Actor", { is_dynamic = function() return true end, is_kinematic = function(a) return a.kinematic end, node = function(a) return a.node end,
		set_kinematic = function(a, on) a.kinematic = on end })
	rawset(_G, "Unit", {
		num_actors = function() return 2 end, actor = function(u, i) return u.actors and u.actors[i] end,
		world_position = function(u, i) return v3((world(u, i))) end, world_rotation = function(u, i) local _, r = world(u, i) return r end,
		alive = function(u) return u.alive end, has_node = function(u, n) return not u.up and index[n] ~= nil end, node = function(_, n) return index[n] end,
		num_scene_graph_items = function(u) return #u.nodes + 1 end, scene_graph_parent = function(u, i) return u.up and u.up[i] or index[pose.REST[pose.NAMES[i + 1]].parent] end,
		has_animation_state_machine = function(u) return u.animated ~= false end,
		local_rotation = function(u, i) return u.nodes[i].r end, local_position = function(u, i) return v3(u.nodes[i].p) end,
		local_scale = function(u, i) return v3(u.nodes[i].s) end,
		set_local_rotation = function(u, i, q) u.nodes[i].r = { q[1], q[2], q[3], q[4] } end,
		set_local_position = function(u, i, p) u.nodes[i].p = { p.x, p.y, p.z } end,
		set_local_scale = function(u, i, p) u.nodes[i].s = { p.x, p.y, p.z } end,
	})
	return pose, unit, index
end
