-- "Leave Photo Mode?", over the picture: a plain box in the middle, as the game's own confirmation has it,
-- the question over the two answers. The arrow keys or the mouse pick, Enter or a click answers, Esc stays.
-- The panel is hidden meanwhile and keeps the input from the game.
local M = { on = false, pick = 1, time = 0, boxes = {}, answer = nil }

M.QUESTION = "Leave Photo Mode?"
M.NOTE = "Poses, equipment, lights and picture settings will be lost."
M.OPTIONS = { { id = "leave", label = "Leave" }, { id = "stay", label = "Stay" } }
-- On a 720-line screen, as the game lays its menus out.
M.WIDTH, M.PAD, M.ROW, M.TITLE, M.TEXT = 420, 22, 34, 24, 18

local function g(name) return rawget(_G, name) end

-- answer(id): called once, with "leave" or "stay".
function M.open(answer)
	M.on, M.pick, M.time, M.answer, M.boxes, M.mouse = true, 1, 0, answer, {}, nil
end

function M.close() M.on, M.answer = false, nil end

local function give(id)
	local fn = M.answer
	M.close()
	if fn then fn(id) end
end

local keys = nil
local function pressed(name)
	local kb = g("Keyboard")
	if not kb then return false end
	keys = keys or {}
	if keys[name] == nil then
		local ok, i = pcall(kb.button_index, name)
		keys[name] = ok and i or false
	end
	if not keys[name] then return false end
	local ok, v = pcall(kb.pressed, keys[name])
	return ok and v == true
end

-- Once a frame. mouse: { x, y, pressed } in pixels from the bottom left, or nil. The press that asked the
-- question doesn't answer it: the first moment is skipped.
M.QUIET = 0.15
function M.input(mouse, dt)
	if not M.on then return end
	M.time = M.time + (dt or 0)
	local cursors = g("CursorManager")
	if cursors then pcall(cursors.set_show_cursor, cursors, true) end
	if M.time < M.QUIET then return end
	local over = nil
	for i, b in ipairs(M.boxes) do
		if mouse and mouse.x >= b.x and mouse.x <= b.x + b.w and mouse.y >= b.y and mouse.y <= b.y + b.h then over = i end
	end
	-- Only a moving mouse picks, so one at rest doesn't fight the keys.
	if mouse then
		local was = M.mouse
		M.mouse = { x = mouse.x, y = mouse.y }
		if over and (not was or was.x ~= mouse.x or was.y ~= mouse.y) then M.pick = over end
	end
	if pressed("up") or pressed("down") or pressed("w") or pressed("s") then M.pick = 3 - M.pick end
	if pressed("esc") then return give("stay") end
	if pressed("enter") or (mouse and mouse.pressed and over) then return give(M.OPTIONS[over and mouse.pressed and over or M.pick].id) end
end

function M.draw(kit, w, h)
	if not (M.on and kit) then return end
	local s = h / 720
	local width = M.WIDTH * s
	local title, text = { font = "body_large", size = math.floor(M.TITLE * s) }, { font = "body", size = math.floor(M.TEXT * s) }
	width = math.max(width, kit:measure(M.NOTE, text) + M.PAD * 2 * s)
	local height = (M.PAD * 2 + M.TITLE + 12 + M.TEXT + 18 + M.ROW * #M.OPTIONS) * s
	local x, y = (w - width) / 2, (h - height) / 2
	kit:layer(700)
	kit:rect(0, 0, w, h, { 0, 0, 0, 90 })
	kit:layer(701)
	kit:rect(x, y, width, height, { 24, 24, 24, 235 })
	kit:layer(703)
	local top = y + height - M.PAD * s - title.size * 0.8
	title.color, text.color = { 255, 255, 255 }, { 178, 178, 178 }
	kit:text(M.QUESTION, x + (width - kit:measure(M.QUESTION, title)) / 2, top, title)
	top = top - (12 + M.TEXT) * s
	kit:text(M.NOTE, x + (width - kit:measure(M.NOTE, text)) / 2, top, text)
	M.boxes = {}
	local blink = 0.5 + 0.5 * math.sin(M.time * 5)
	for i, o in ipairs(M.OPTIONS) do
		local by = y + (M.PAD + (#M.OPTIONS - i) * M.ROW) * s
		local b = { x = x + 10 * s, y = by, w = width - 20 * s, h = (M.ROW - 4) * s }
		M.boxes[i] = b
		local on = i == M.pick
		if on then
			kit:layer(702)
			kit:rect(b.x, b.y, b.w, b.h, { 255, 255, 255, 52 - 18 * blink })
		end
		kit:layer(703)
		local style = { font = "body_large", size = title.size, color = on and { 255, 255, 255 } or { 178, 178, 178 } }
		kit:text(o.label, x + (width - kit:measure(o.label, style)) / 2, b.y + (b.h - style.size * 0.7) / 2, style)
	end
end

return M
