-- The skeleton of a character that isn't a Helldiver, read off the unit: an enemy, or anyone else the
-- game animates. The game's build has no names for the bones, so a bone is called "#" and its number in
-- the unit, which src/pose.lua holds like any other. The same kind of enemy always has the same numbers.
local pose = obsidian.module("src/pose")

local M = {}
local V = pose

M.JOINT = 0.08   -- how far a joint is from the one before it to get a handle, as a share of the size
M.CHAIN = 5      -- the most bones a dragged handle pulls along
M.MIN_NODES = 20 -- units with fewer are doors, guns and the like

local function g(name) return rawget(_G, name) end
local function name_of(i) return i == 0 and "root" or "#" .. i end
M.name_of = name_of

local function read(unit)
	local U, Q = g("Unit"), g("Quaternion")
	local n = U.num_scene_graph_items(unit)
	local up, at, turn = {}, {}, {}
	for i = 0, n - 1 do
		up[i] = i > 0 and (U.scene_graph_parent(unit, i) or 0) or nil
		local p = U.world_position(unit, i)
		at[i] = { p.x, p.y, p.z }
		turn[i] = { Q.to_elements(U.world_rotation(unit, i)) }
	end
	return n, up, at, turn
end

-- { nodes, by_id, parent = { bone = bone }, frames, lines = { { a, b } ... }, size }, or nil for a unit
-- with nothing to pose. nodes are as in src/poser.lua's M.NODES.
function M.rig(unit)
	local n, up, at, turn = read(unit)
	local size = 0
	for i = 1, n - 1 do size = math.max(size, V.length(V.sub(at[i], at[0]))) end
	if n < 3 or size < 0.05 then return nil end
	local apart = size * M.JOINT

	-- The joints: the nodes away from the joint they hang from. above: that joint. Meshes and markers sit
	-- on top of the root or of a joint, and stay out.
	local joint, above, kids = { [0] = true }, {}, { [0] = {} }
	local function joint_over(i)
		local a = up[i]
		while a and not joint[a] do a = up[a] end
		return a or 0
	end
	-- A node can come before the one it hangs from, so the order is by depth.
	local order, depth = {}, { [0] = 0 }
	local function depth_of(i)
		if not depth[i] then depth[i] = 0 depth[i] = depth_of(up[i]) + 1 end
		return depth[i]
	end
	for i = 1, n - 1 do order[#order + 1] = i depth_of(i) end
	table.sort(order, function(a, b) if depth[a] ~= depth[b] then return depth[a] < depth[b] end return a < b end)
	for _, i in ipairs(order) do
		local a = joint_over(i)
		if V.length(V.sub(at[i], at[a])) >= apart then
			joint[i], above[i], kids[i] = true, a, {}
			kids[a][#kids[a] + 1] = i
		end
	end

	local rig = { nodes = {}, by_id = {}, parent = {}, frames = {}, lines = {}, size = size }
	for i = 1, n - 1 do rig.parent[name_of(i)] = name_of(up[i]) end

	-- A bone's axes in the bone's own space: z along it, x level where that can be.
	local function frame(i)
		local to = kids[i] and kids[i][1]
		local z = to and V.dir(V.sub(at[to], at[i])) or above[i] and V.dir(V.sub(at[i], at[above[i]])) or { 0, 0, 1 }
		local x = V.dir(V.cross(math.abs(z[3]) > 0.9 and { 0, 1, 0 } or { 0, 0, 1 }, z))
		rig.frames[name_of(i)] = V.unit(V.mul(V.inv(turn[i]), V.from_axes(x, V.cross(z, x), z)))
	end

	local function add(node)
		node.set = "body"
		rig.nodes[#rig.nodes + 1] = node
		rig.by_id[node.id] = node
	end
	add({ id = "place", label = "Position", kind = "place", at = "root", turns = {}, owns = {} })
	local ends, middles, number = {}, {}, 0
	for _, i in ipairs(order) do
		if joint[i] then
			frame(i)
			local id, a = name_of(i), above[i]
			if a == 0 then
				-- Hangs from the root: the body itself.
				add({ id = id, label = "Body", kind = "body", at = id, turns = { id }, owns = { id } })
			else
				rig.lines[#rig.lines + 1] = { name_of(a), id }
				-- The bones from here up to the last fork, the outermost last.
				local chain, c = { id }, up[i]
				while c and c ~= 0 and #chain < M.CHAIN and not (joint[c] and (#kids[c] > 1 or above[c] == 0)) do
					table.insert(chain, 1, name_of(c))
					c = up[c]
				end
				local node = { id = id, at = id, turns = { id }, joint = true, last = #kids[i] == 0 }
				if #chain > 1 then
					node.kind, node.chain, node.owns = "strip", chain, chain
				else
					-- Right on a fork: the fork turns.
					local fork = name_of(up[i])
					node.kind, node.pivot, node.lean, node.owns = "lean", fork, { fork }, { id }
				end
				local list = node.last and ends or middles
				list[#list + 1] = node
			end
		end
	end
	-- The ends of the limbs first: where handles crowd each other, the first ones show.
	for _, list in ipairs({ ends, middles }) do
		for _, node in ipairs(list) do
			number = number + 1
			node.label = "Joint " .. number
			add(node)
		end
	end
	if #rig.nodes < 3 then return nil end
	return rig
end

-- Anyone in the world the game animates who isn't in skip ({ [unit] = true }): the crew of the ship and
-- whoever else walks around. Looks through every unit, so not for every frame.
function M.others(skip)
	local U, W, A = g("Unit"), g("World"), g("Application")
	local out = {}
	if not (W and A and W.units and A.main_world and U.has_animation_state_machine) then return out end
	local world = A.main_world()
	for _, unit in pairs(world and W.units(world) or {}) do
		if not skip[unit] and U.alive(unit) and U.has_animation_state_machine(unit) and U.num_scene_graph_items(unit) >= M.MIN_NODES then
			out[#out + 1] = unit
		end
	end
	return out
end

return M
