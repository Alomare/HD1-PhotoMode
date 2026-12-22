-- Photo Mode while it's open: the game stopped (alone in the lobby), the screen cleared, the camera
-- taken, the keys and the mouse read raw for it, the music paused and the ship's music after a while.
-- stop() puts every one of those back.
local settings = obsidian.module("src/settings")
local camera = obsidian.module("src/camera")
local look = obsidian.module("src/look")
local lights = obsidian.module("src/lights")
local sky = obsidian.module("src/sky")
local backdrop = obsidian.module("src/backdrop")
local overlay = obsidian.module("src/overlay")
local music = obsidian.module("src/music")
local gizmo = obsidian.module("src/gizmo")
local helldiver = obsidian.module("src/helldiver")
local pose_data = obsidian.module("src/pose")
local poser = obsidian.module("src/poser")
local creature = obsidian.module("src/creature")
local wardrobe = obsidian.module("src/wardrobe")
local confirm = obsidian.module("src/confirm")

local M = {
	active = false, api = nil, panel = nil, cam = nil, anchor = nil, pose = nil, alone = false,
	music_time = 0, music_started = false, hidden = {}, helldivers = "shown",
	sky = "off", sky_brightness = 1, caption = "", caption_place = "bottom_left", caption_size = 40, last_keys = {}, cape = true,
	self_id = nil, solo = false, backdrop = false, backdrop_color = "green",
}

-- What needs a mission's content, and so stays off on the ship: the lights are beacon flares from the
-- mission's packages, the skies, the backdrops and the time of day belong to a planet's look, and the
-- dust and cloud shadows are layers of a planet's shading. Weapon models are loaded in missions only.
M.MISSION_ONLY = { lights = true, sky = true, backdrop = true, time = true, dust = true, clouds = true, weapons = true }
M.SHIP_ONLY_REASON = "Not available on the ship."

-- Whether a part of Photo Mode works where it's open: true, or false and the reason to show.
function M.supports(feature)
	if M.place == "ship" and M.MISSION_ONLY[feature] then return false, M.SHIP_ONLY_REASON end
	return true
end

local function where(api)
	if api.game.in_mission() then return "mission" end
	if api.game.on_ship and api.game.on_ship() then return "ship" end
	return nil
end

-- The parts of the game's screen Photo Mode mutes (obsidian.ui.mute): the whole HUD, hints, the chat,
-- the sample counter and the save icon.
M.MUTED = { "hud", "hints", "chat", "samples", "save_icon" }
M.SKY_BRIGHTNESS = 1
M.MUSIC_DELAY = 5 -- seconds of quiet, then the track at the Music level setting
M.DETAIL = 10 -- how much farther the engine keeps detailed models, for a camera far from the game's own
M.CHEST = 1.2 -- metres over the feet that an orbit and the focus aim at

local function g(name) return rawget(_G, name) end

local function toast(text)
	if M.api and M.api.menu and M.api.menu.toast then M.api.menu.toast(text) end
end

local function my_chest()
	local unit = M.api.game.my_unit()
	local U = g("Unit")
	if not unit or not U then return nil end
	local ok, p = pcall(U.world_position, unit, 0)
	if not ok or not p then return nil end
	return { x = p.x, y = p.y, z = p.z + M.CHEST }
end

-- Keys by the game's names, looked up once.
local KEYS = { forward = "w", back = "s", left = "a", right = "d", down = "q", up = "e", rise = "space", sink = "left ctrl",
	fast = "left shift", slow = "left alt", roll_left = "z", roll_right = "c" }
local indices = nil

local function key_indices()
	if indices then return indices end
	indices = {}
	local kb = g("Keyboard")
	for k, name in pairs(KEYS) do
		local ok, i = pcall(kb.button_index, name)
		if ok and i then indices[k] = i end
	end
	return indices
end

local function held(name)
	local i = key_indices()[name]
	if not i then return false end
	local ok, v = pcall(g("Keyboard").button, i)
	return ok and type(v) == "number" and v > 0.5
end

local function tapped(name)
	local i = key_indices()[name]
	if not i then return false end
	local ok, v = pcall(g("Keyboard").pressed, i)
	return ok and v == true
end

local mouse_ids = nil

local function mouse()
	local m = g("Mouse")
	if not m then return nil end
	local ok, r = pcall(function()
		if not mouse_ids then
			local found, delta = pcall(m.axis_index, "mouse")
			mouse_ids = { delta = found and delta or nil, cursor = m.axis_index("cursor"), wheel = m.axis_index("wheel"), right = m.button_index("right") }
		end
		if not mouse_ids.left then mouse_ids.left = m.button_index("left") end
		local out = { right = m.button(mouse_ids.right) > 0.5, wheel = m.axis(mouse_ids.wheel).y, cursor = m.axis(mouse_ids.cursor),
			left = m.button(mouse_ids.left) > 0.5, left_pressed = m.pressed(mouse_ids.left) == true }
		if mouse_ids.delta then out.delta = m.axis(mouse_ids.delta) end
		return out
	end)
	return ok and r or nil
end

local last_cursor = nil

-- What the keys, the mouse and a pad ask of the camera this frame.
function M.read_input(dt)
	local input = { move = { x = 0, y = 0, z = 0 }, look = { x = 0, y = 0 }, zoom = 0, turn = 0, roll = 0 }
	if confirm.on then
		M.mouse_now = mouse()
		return input
	end
	if M.locked then
		M.mouse_now = mouse()
		return input
	end
	-- A number typed into the panel takes no letters, so the camera keeps moving. Obsidian API before
	-- 1.29.2 doesn't say what is typed, and then every key stays with the panel.
	if M.panel then
		local typing, kind = M.panel:typing()
		if typing and kind ~= "number" then return input end
	end
	local mv = input.move
	if held("forward") then mv.y = mv.y + 1 end
	if held("back") then mv.y = mv.y - 1 end
	if held("right") then mv.x = mv.x + 1 end
	if held("left") then mv.x = mv.x - 1 end
	local iso = M.cam and M.cam.mode == "isometric"
	if iso then
		if tapped("down") then input.turn = input.turn - 1 end
		if tapped("up") then input.turn = input.turn + 1 end
	else
		if held("up") or held("rise") then mv.z = mv.z + 1 end
		if held("down") or held("sink") then mv.z = mv.z - 1 end
	end
	if held("roll_left") then input.roll = input.roll - 40 end
	if held("roll_right") then input.roll = input.roll + 40 end
	input.fast, input.slow = held("fast"), held("slow")
	local m = mouse()
	if m then
		local rate = 0.12 * settings.get("look_speed")
		local dx, dy = 0, 0
		if m.delta then
			dx, dy = m.delta.x, m.delta.y
		elseif last_cursor then
			dx, dy = m.cursor.x - last_cursor.x, m.cursor.y - last_cursor.y
		end
		last_cursor = { x = m.cursor.x, y = m.cursor.y }
		-- Moving the mouse up looks up: the cursor's y grows upward, and pitch grows looking up, but
		-- the mouse's own movement counts down the screen.
		if m.right then
			input.look.x = dx * rate
			input.look.y = -dy * rate * (settings.get("invert") and -1 or 1)
		end
		M.set_looking(m.right)
		M.mouse_now = m
		-- While a handle is dragged the wheel pushes it nearer or farther instead.
		if m.wheel ~= 0 and not poser.drag and not (M.panel and M.panel:under_mouse()) then input.zoom = m.wheel > 0 and 1 or -1 end
	end
	-- A pad's sticks, where there is one: the left moves, the right looks.
	local pad = g("Pad1")
	if pad then
		pcall(function()
			local l, r = pad.axis(pad.axis_index("left")), pad.axis(pad.axis_index("right"))
			if math.abs(l.x) > 0.15 then mv.x = mv.x + l.x end
			if math.abs(l.y) > 0.15 then mv.y = mv.y + l.y end
			if math.abs(r.x) > 0.15 then input.look.x = input.look.x + r.x * 120 * dt * settings.get("look_speed") end
			if math.abs(r.y) > 0.15 then input.look.y = input.look.y + r.y * 90 * dt * settings.get("look_speed") end
		end)
	end
	mv.x, mv.y, mv.z = math.max(-1, math.min(1, mv.x)), math.max(-1, math.min(1, mv.y)), math.max(-1, math.min(1, mv.z))
	return input
end

-- The cursor hides while the right button turns the camera, where the API's panel can let it go.
function M.set_looking(on)
	if M.looking == on then return end
	M.looking = on
	local p = M.panel
	if p and type(p.set_cursor_hidden) == "function" then pcall(p.set_cursor_hidden, p, on) end
end

local function mute(on)
	local ui = obsidian.ui
	if type(ui) ~= "table" then return end
	for _, id in ipairs(M.MUTED) do
		local fn = on and ui.mute or ui.unmute
		if type(fn) == "function" then pcall(fn, id) end
	end
	if type(ui.solo) == "function" then
		pcall(ui.solo, on and { "obsidian.api", M.self_id } or nil)
		M.solo = on
	end
end

function M.status()
	if not M.active then return "" end
	if not M.alone then return "LIVE" end
	local scale = M.api.world.time_now()
	if scale <= 0 then return "PAUSED" end
	if scale < 1 then return string.format("SLOW %gx", scale) end
	return "LIVE"
end

-- The planet's exposure and bloom threshold, for filters that nudge them (look.planet).
local function read_planet(api)
	look.planet = {}
	if not api.world.planet_shading then return end
	local ok, exposure = pcall(api.world.planet_shading, "exposure")
	if ok and type(exposure) == "number" then look.planet.exposure = exposure end
	local got, bloom = pcall(api.world.planet_shading, "bloom_threshold_offset")
	if got and type(bloom) == "table" and tonumber(bloom[1]) then
		look.planet.bloom, look.planet.bloom_y = tonumber(bloom[1]), tonumber(bloom[2])
	end
end

-- Third Person Camera moves the view itself every frame, so the camera Photo Mode takes would never
-- reach the screen. HD2CAM_OVERLAY is the global that mod sets when the game loads it.
local function third_person_camera()
	return rawget(_G, "HD2CAM_OVERLAY") ~= nil
end

-- Opens Photo Mode. Answers true, or false and the reason it gave the player.
function M.start()
	local api = M.api
	if M.active then return true end
	if third_person_camera() then
		toast("Photo Mode is not available with Third Person Camera.")
		return false, "third_person_camera"
	end
	local place = where(api)
	if not place then
		toast("Photo Mode is available in missions and on the ship.")
		return false, "not_in_mission"
	end
	M.place = place
	-- From the key with the pause menu open: it closes first, as Resume does.
	local st = api.game.state()
	if type(st) == "table" and st.active_screen and type(st.pop_menu) == "function" then pcall(st.pop_menu, st) end
	local ok, why = api.world.camera.take()
	if not ok then
		toast("Camera unavailable.")
		return false, why
	end
	M.active = true
	look.reset()
	-- The planets' scrolling dust is a layer over the whole screen, made for the camera high above:
	-- off from any other view, and back with R on its row. The ship has none.
	if place == "mission" then look.set("dust", 0) end
	local pose = api.world.camera.get()
	local chest = my_chest()
	M.cam = camera.new(pose, chest)
	M.cam.fov = pose.fov
	M.start_fov = pose.fov
	M.anchor = chest or pose.position
	M.pose = pose
	M.alone = api.game.alone()
	if M.alone then
		api.world.time_scale(settings.get("time"))
	else
		toast("Other players in the lobby: the game keeps running.")
	end
	api.world.camera.photo(true)
	mute(true)
	api.music.pause()
	M.music_time, M.music_started = 0, false
	M.controls_hidden, M.sky_warned = false, false
	M.tab, M.look_wait = 1, 0.5
	M.helldivers, M.hidden = "shown", {}
	M.other_units, M.others_wait = nil, 0
	M.sky = M.default_sky()
	M.sky_brightness = M.SKY_BRIGHTNESS
	M.backdrop, M.backdrop_warned = false, false
	M.cape = true
	helldiver.begin(api.game.my_unit(), api)
	wardrobe.api = api
	wardrobe.find_colors()
	M.find_helldivers()
	-- The planet's fog as the mission set it, before any change, for the Fog slider.
	read_planet(api)
	look.planet_fog = nil
	if api.world.planet_shading then
		local fog = api.world.planet_shading("fog_depth_range")
		if type(fog) == "table" and fog[1] and fog[2] then look.planet_fog = { fog[1], fog[2] } end
	end
	if api.world.detail then pcall(api.world.detail, M.DETAIL) end
	if M.panel then M.panel:open(1) end
	return true
end

local function show_helldivers()
	for unit in pairs(M.hidden) do
		pcall(M.api.world.visible, unit, true)
		-- The size it's posed with goes on again.
		local h = pose_data.held[unit]
		if h then h.hidden, h.rooted = false, true end
	end
	M.hidden = {}
end

-- "SCOUT COMMANDER" as "Scout commander".
local function plain_name(name)
	if type(name) ~= "string" or name == "" then return nil end
	return name:sub(1, 1):upper() .. name:sub(2):lower()
end

-- The other characters the game animates, looked for less often: it goes through every unit.
M.OTHERS_EVERY = 4
local function others(api, seen)
	M.others_wait = (M.others_wait or 0) - 0.5
	if M.others_wait <= 0 or not M.other_units then
		M.others_wait = M.OTHERS_EVERY
		-- Helldivers that can't be posed, and what they carry, aren't anyone else.
		local skip = {}
		for unit in pairs(seen) do skip[unit] = true end
		for _, p in ipairs(api.game.all_avatars()) do if p.unit then skip[p.unit] = true end end
		local all = {}
		for unit in pairs(skip) do all[#all + 1] = unit end
		for _, unit in ipairs(all) do
			local ok, parts = pcall(api.world.parts_of, unit)
			for _, u in ipairs(ok and type(parts) == "table" and parts or {}) do skip[u] = true end
		end
		local ok, units = pcall(creature.others, skip)
		M.other_units = ok and units or {}
	end
	return M.other_units
end

-- Who can be posed: the player's Helldiver, the bots of this machine, the enemies and the other characters
-- around, alone in the lobby only, where nobody else's game goes on meanwhile.
function M.find_helldivers()
	local list, seen = {}, {}
	local function add(unit, name, other)
		if unit and not seen[unit] and pose_data.alive(unit) and (other or pose_data.node(unit, "spine4")) then
			seen[unit] = true
			list[#list + 1] = { unit = unit, name = name, creature = other }
		end
	end
	if M.alone then
		add(M.api.game.my_unit(), "Player")
		if M.api.bots and M.api.bots.all then
			local ok, bots = pcall(M.api.bots.all)
			for i, b in ipairs(ok and bots or {}) do
				local got, unit = pcall(b.unit, b)
				local dead = type(b.dead) == "function" and select(2, pcall(b.dead, b)) == true
				if got and not dead then add(unit, type(b.name) == "string" and b.name or "Bot " .. i) end
			end
		end
		local enemies = M.api.enemies
		if enemies and enemies.list then
			local ok, units = pcall(enemies.list)
			for _, unit in ipairs(ok and units or {}) do
				local got, info = pcall(enemies.info, unit)
				add(unit, got and type(info) == "table" and plain_name(info.name) or "Enemy", true)
			end
		end
		for _, unit in ipairs(others(M.api, seen)) do add(unit, "Character", true) end
	end
	local before = #poser.order
	poser.set_subjects(list)
	if #poser.order ~= before and M.panel and type(M.panel.refresh) == "function" and M.panel:is_open() then pcall(M.panel.refresh, M.panel) end
end

-- The Helldiver the Helldiver and Pose tabs work on.
function M.subject() return poser.person and poser.person.unit or M.api.game.my_unit() end

local function cape_unit()
	local unit = M.api.game.my_unit()
	return unit and M.api.world.cape_of and M.api.world.cape_of(unit) or nil
end

-- Shows or hides the player's cape, which is cloth and doesn't follow a change of size or place.
function M.set_cape(on)
	M.cape = on ~= false
	local cape = cape_unit()
	if cape and not M.hidden[M.api.game.my_unit()] then pcall(M.api.world.visible, cape, M.cape) end
end

-- Shown, "mine" or "all" hidden.
function M.set_helldivers(which)
	M.helldivers = which
	show_helldivers()
	if which ~= "shown" then
		for _, p in ipairs(M.api.game.all_avatars()) do
			if p.unit and (which == "all" or p.owned) and M.api.world.visible(p.unit, false) then
				M.hidden[p.unit] = true
				if pose_data.held[p.unit] then pose_data.held[p.unit].hidden = true end
			end
		end
	end
	if not M.cape and not M.hidden[M.api.game.my_unit()] then M.set_cape(false) end
end

function M.stop()
	if not M.active then return end
	local api = M.api
	M.active = false
	confirm.close()
	if M.panel and M.panel:is_open() then M.panel:close() end
	pcall(api.world.camera.release)
	pcall(api.world.camera.photo, false)
	mute(false)
	pcall(music.stop)
	pcall(api.music.resume)
	-- Shown first, so the Helldiver goes back to the size it had, not the hidden one.
	show_helldivers()
	pcall(poser.stop)
	pcall(helldiver.restore, api)
	pcall(wardrobe.stop)
	if not M.cape then
		local cape = cape_unit()
		if cape then pcall(api.world.visible, cape, true) end
		M.cape = true
	end
	if api.world.detail then pcall(api.world.detail, nil) end
	M.set_looking(false)
	gizmo.selected, gizmo.drag = nil, nil
	pcall(api.world.time_scale, 1)
	look.restore(api)
	lights.clear()
	sky.hide()
	pcall(backdrop.hide)
	M.backdrop = false
	show_helldivers()
	M.sky = "off"
end

-- Closes Photo Mode as the player asks for it: with a question first, unless that is turned off. The panel
-- closes itself on Esc, so it opens again, hidden, to keep the game's input held back.
function M.leave()
	if not M.active or confirm.on then return end
	if not settings.get("confirm") or not M.panel or where(M.api) ~= M.place then return M.stop() end
	if not M.panel:is_open() and M.panel:open(M.tab or 1) == false then return M.stop() end
	M.set_looking(false)
	poser.drag = nil
	M.panel:hide(true)
	confirm.open(function(id)
		if id == "leave" then return M.stop() end
		M.panel:hide(M.controls_hidden == true)
	end)
end

function M.toggle()
	if M.active then M.leave() else M.start() end
end

-- The Helldiver's chest, or nil.
function M.chest() return my_chest() end

-- A point some metres ahead of the camera.
function M.ahead(metres)
	local p = M.pose
	local f = camera.forward(p.yaw, p.pitch)
	return { x = p.position.x + f.x * metres, y = p.position.y + f.y * metres, z = p.position.z + f.z * metres }
end

-- The camera back by the Helldiver: behind and above in Free mode, the point to circle otherwise.
function M.recenter()
	local chest = my_chest()
	if not chest or not M.cam then return "No Helldiver to go back to." end
	local c = M.cam
	M.anchor = chest
	if c.mode == "free" then
		local f = camera.forward(c.yaw, 0)
		c.position = { x = chest.x - f.x * 6, y = chest.y - f.y * 6, z = chest.z + 2 }
		c.pitch = -15
	else
		c.pivot = chest
	end
end

-- Where pictures go, worked out once.
function M.folder()
	if M.folder_path == nil then M.folder_path = M.api.capture.folder("Helldivers") or false end
	return M.folder_path or nil
end

-- The time of day the sky follows: the one set in the panel, or the mission's own.
local function hour_now()
	local h = look.state.time
	if h then return h end
	local st = M.api.game.state()
	local level = type(st) == "table" and st.generated_level
	local name = level and level.shading_environment_setting
	return ({ dawn = 6.5, day = 12, dusk = 18, night = 0 })[name] or 12
end

-- The sky Photo Mode opens with: the one matching the time, where the mod's skies are loaded.
function M.default_sky()
	if M.supports("sky") and sky.available() then return "auto" end
	return "off"
end

-- Whether the solid backdrop is asked for and can show here.
function M.backdrop_shown()
	return M.backdrop == true and M.supports("backdrop") and backdrop.available()
end

function M.sky_name()
	if M.sky == "off" then return nil end
	if M.sky == "auto" then return look.sky_of(hour_now()) end
	return M.sky
end

local REASONS = {
	no_ffi = "Pictures can't be saved in this game: the game's FFI is missing.",
	not_windows = "Pictures can be saved on Windows only.",
	black = "The picture came back black. Borderless or windowed mode lets it through.",
	no_window = "The game window wasn't found.",
	minimized = "The game window is minimized.",
}

function M.take_picture()
	if not M.active then return false end
	local api = M.api
	if api.capture.busy() then return false end
	local opts = { format = settings.get("format"), quality = settings.get("quality"), keep = true }
	local ratio = overlay.ratio_of(settings.get("aspect"))
	if ratio and not settings.get("bars") then opts.aspect = ratio end
	local ok, why = api.capture.shot(opts, function(path, reason)
		overlay.flash_now()
		if path then
			toast("Saved " .. path:match("[^\\/]+$"))
		else
			toast(REASONS[reason] or "The picture wasn't saved.")
		end
	end)
	if not ok then toast(REASONS[why] or "The picture wasn't saved.") end
	return ok
end

local function ground_under(p)
	local hit, at = M.api.world.raycast({ x = p.x, y = p.y, z = p.z + 1 }, { x = p.x, y = p.y, z = p.z - 300 })
	if hit and at then return at.z end
	return nil
end

-- Once a frame, from main.lua.
function M.frame(dt)
	if not M.active then return end
	local api = M.api
	if where(api) ~= M.place then return M.stop() end
	-- Someone joined: the game runs again, as when Photo Mode opens with company, or this game would
	-- part from theirs (Obsidian API keeps a stopped game stopped until the screen changes).
	if M.alone and not api.game.alone() then
		M.alone, M.settling = false, false
		-- Posing is for a game nobody else is in.
		poser.stop()
		wardrobe.stop()
		pcall(api.world.time_scale, 1)
		toast("A player joined: the game keeps running.")
		if M.panel and type(M.panel.refresh) == "function" then pcall(M.panel.refresh, M.panel) end
	end
	if M.panel and M.panel:is_open() and type(M.panel.tab_number) == "function" then M.tab = M.panel:tab_number() end
	M.look_wait = (M.look_wait or 0) - dt
	if M.look_wait <= 0 then
		M.look_wait = 0.5
		M.find_helldivers()
	end
	local input = M.read_input(dt)
	local c = M.cam
	local pose = camera.update(c, input, dt, { speed = settings.get("move_speed"), smoothing = settings.get("smoothing"),
		aspect = (function() local w, h = g("Application").resolution() return w / math.max(1, h) end)() })
	-- Held near the player and above the ground, where those are asked for.
	local range = settings.get("range")
	if range < 300 then
		if c.mode == "free" then
			c.position = camera.limit(c.position, M.anchor, range)
		else
			c.pivot = camera.limit(c.pivot, M.anchor, range)
		end
	end
	if settings.get("ground") and c.mode ~= "isometric" then
		local floor = ground_under(pose.position)
		if floor and pose.position.z < floor + 0.4 then
			pose.position.z = floor + 0.4
			if c.mode == "free" and c.position.z < floor + 0.4 then c.position.z = floor + 0.4 end
		end
	end
	look.extra, look.forced = {}, {}
	local solid = M.backdrop_shown()
	if solid then
		-- The backdrop is behind everything: no sky, and nothing that would change the colour.
		if sky.prop then sky.hide() end
		local exposure = look.exposure_now()
		local shown, why = backdrop.show(api, M.backdrop_color, pose.position, exposure)
		if shown then
			pose.far = math.max(pose.far or 0, backdrop.far())
			look.forced = backdrop.forced(look.planet.bloom_y, exposure)
			backdrop.tick(api, dt)
		elseif not M.backdrop_warned then
			M.backdrop_warned = true
			obsidian.log("photo mode: backdrop " .. tostring(M.backdrop_color) .. " not shown: " .. tostring(why))
		end
	elseif backdrop.color then
		backdrop.hide()
	end
	local name = not solid and M.supports("sky") and M.sky_name() or nil
	if name then
		-- The planet's fog covers the dome as it covers the level: Fog on the Look tab thins it.
		local shown, why = sky.show(api, name, pose.position, M.sky_brightness)
		if shown then
			pose.far = math.max(pose.far or 0, sky.far())
		elseif not M.sky_warned then
			M.sky_warned = true
			obsidian.log("photo mode: sky " .. name .. " not shown: " .. tostring(why))
		end
	elseif sky.prop then
		sky.hide()
	end
	api.world.camera.set(pose)
	M.pose = pose
	local focus = nil
	if look.state.dof and look.get("focus_player") then
		local chest = my_chest()
		if chest then focus = math.max(0.5, camera.depth_of(pose, chest)) end
	end
	look.apply(api, focus)
	wardrobe.tick()
	M.settle_pose(dt)
	if settings.get("music") and not M.music_started then
		M.music_time = M.music_time + dt
		if M.music_time >= M.MUSIC_DELAY then
			M.music_started = true
			-- The ship plays its own music, in a world of its own: it only comes back.
			if M.place == "ship" then api.music.resume() else music.start(settings.get("music_db")) end
		end
	end
	music.tick(dt)
	-- The left mouse button in the picture: the lights' markers and handles, and focus by double click.
	local m = M.mouse_now
	if confirm.on then
		confirm.input(m and { x = m.cursor.x, y = m.cursor.y, pressed = m.left_pressed }, dt)
	elseif m and not M.controls_hidden and not api.capture.busy() then
		if M.posing() and poser.input({ pose = pose, dt = dt, to_screen = api.world.to_screen, slow = input.slow,
			screen_h = select(2, g("Application").resolution()), over_panel = M.panel and M.panel:under_mouse(),
			mouse = { x = m.cursor.x, y = m.cursor.y, held = m.left, pressed = m.left_pressed, wheel = m.wheel > 0 and 1 or m.wheel < 0 and -1 or 0 } }) then return end
		gizmo.input({ lights = M.posing() and { list = {} } or lights, pose = pose, dt = dt, to_screen = api.world.to_screen,
			screen_h = select(2, g("Application").resolution()),
			over_panel = M.panel and M.panel:under_mouse(),
			mouse = { x = m.cursor.x, y = m.cursor.y, held = m.left, pressed = m.left_pressed },
			-- Clicks belong to the handles while posing.
			on_focus = not (M.POSE_TAB and M.tab == M.POSE_TAB) and M.focus_at_cursor or nil })
	end
end

-- Whether the handles for posing are up: on the Pose tab.
function M.posing() return M.alone and M.POSE_TAB ~= nil and M.tab == M.POSE_TAB and poser.current ~= nil end

-- Lets a posed Helldiver's cape hang on its own while the game runs for a moment, then holds it again.
M.CAPE_TIME = 1.5
function M.drop_cape()
	if not poser.loosen_cape(true) then return "No Helldiver to pose." end
	helldiver.settle = math.max(helldiver.settle, M.CAPE_TIME)
end

-- A pose blends in while the game runs for a moment, then the game stops again at the speed picked.
function M.settle_pose(dt)
	if helldiver.settle <= 0 then return end
	if not M.settling then
		M.settling = true
		if M.alone then M.api.world.time_scale(1) end
	end
	helldiver.settle = helldiver.settle - dt
	if helldiver.settle <= 0 then
		M.settling = false
		if poser.current and poser.current.loose then poser.loosen_cape(false) end
		if M.alone then M.api.world.time_scale(settings.get("time")) end
	end
end

-- Sends a pose. Answers a line for the panel when it didn't go. (M.pose is the camera's pose.)
function M.set_pose(id)
	if poser.current and poser.current.creature then return "Only for Helldivers." end
	local unit = M.subject()
	-- Parts posed by hand would hide the animation: they go back first, as one step to undo.
	local s = poser.current
	if s and next(s.data.bones) then
		poser.note()
		s.data.bones = {}
	end
	local ok, why = helldiver.pose(id, unit)
	if ok then return nil end
	if why == "no_helldiver" then return "No Helldiver to pose." end
	return "The Helldiver can't take that pose here."
end

-- Focus on what's under the cursor: depth of field on, at that distance.
function M.focus_at_cursor()
	local point = M.api.world.cursor()
	if not (point and M.pose) then return end
	local d = camera.depth_of(M.pose, point)
	if d <= 0 then return end
	look.set("dof", true)
	look.set("focus_player", false)
	look.set("focus", math.max(0.5, math.min(100, d)))
	toast(string.format("Focus %.1f m", d))
	if M.panel then M.panel:refresh() end
end

-- Shows or hides everything Photo Mode draws over the game: the panel, the key guide and the markers.
function M.set_controls_hidden(on)
	M.controls_hidden = on
	if M.panel then M.panel:hide(on) end
end

-- What the overlay draws this frame.
function M.view()
	local guide = nil
	if settings.get("guide") and not M.controls_hidden and not confirm.on then
		local iso = M.cam and M.cam.mode == "isometric"
		local posing = M.posing()
		guide = {
			{ keys = { "W", "A", "S", "D" }, label = "Move" },
			{ keys = { "Q", "E" }, label = iso and "Turn" or "Down / up" },
			{ keys = { "Shift" }, label = "Fast" }, { keys = { "Alt" }, label = "Slow" },
			{ keys = { "RMB" }, label = "Look" },
			{ keys = { "Wheel" }, label = M.cam and M.cam.mode == "free" and "Zoom lens" or "Distance" },
			{ keys = { "Z", "C" }, label = "Roll" },
			posing and { keys = { "LMB" }, label = "Pose" } or { keys = { "LMB x2" }, label = "Focus" },
			{ keys = { "P" }, label = "Take photo" }, { keys = { "H" }, label = "Hide controls" }, { keys = { "F7" }, label = "Exit" },
		}
		if posing then table.insert(guide, 9, { keys = { "U" }, label = "Undo" }) end
	end
	-- The color overlay and grain would cover the backdrop too.
	local solid = backdrop.color ~= nil
	local film = nil
	if not solid and (look.get("grain") or 0) > 0 then
		film = { grain = look.get("grain"), grain_type = look.get("grain_type"), grain_size = look.get("grain_size") }
	end
	return {
		film = film,
		tint = look.color(look.get("tint_color")), tint_amount = not solid and look.state.tint or 0, aspect = settings.get("aspect"), bars = settings.get("bars"),
		grid = settings.get("grid"), caption = M.caption, caption_place = M.caption_place, caption_size = M.caption_size, guide = guide,
		capturing = M.api.capture.busy(), markers = not M.controls_hidden and not confirm.on and { lights = M.posing() and { list = {} } or lights, posing = M.posing(), pose = M.pose, to_screen = M.api.world.to_screen } or nil,
	}
end

return M
