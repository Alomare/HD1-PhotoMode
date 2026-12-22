-- The question before Photo Mode closes (src/confirm.lua).
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

local function setup()
	local down = {}
	rawset(_G, "Keyboard", { button_index = function(n) return n end, pressed = function(n) local v = down[n] down[n] = nil return v == true end, button = function() return 0 end })
	rawset(_G, "CursorManager", nil)
	local confirm = obsidian.module("src/confirm")
	local answers = {}
	confirm.open(function(id) answers[#answers + 1] = id end)
	return confirm, down, answers
end

test("the press that asked doesn't answer", function()
	local confirm, down, answers = setup()
	down.esc = true
	confirm.input(nil, 0.016)
	eq(#answers, 0)
	down.esc = nil
	confirm.input(nil, 0.3)
	down.enter = true
	confirm.input(nil, 0.016)
	eq(answers[1], "leave")
	eq(confirm.on, false)
end)

test("Esc stays, and the arrows change the answer", function()
	local confirm, down, answers = setup()
	confirm.input(nil, 1)
	down.esc = true
	confirm.input(nil, 0.016)
	eq(answers[1], "stay")
	confirm.open(function(id) answers[#answers + 1] = id end)
	confirm.input(nil, 1)
	down.down = true
	confirm.input(nil, 0.016)
	down.enter = true
	confirm.input(nil, 0.016)
	eq(answers[2], "stay")
end)

test("a click on an answer gives it, and one beside it nothing", function()
	local confirm, _, answers = setup()
	local kit = { layer = function() end, rect = function() end, text = function() end, measure = function(_, s) return #s * 8 end }
	confirm.draw(kit, 1920, 1080)
	confirm.input(nil, 1)
	confirm.input({ x = 5, y = 5, pressed = true }, 0.016)
	eq(#answers, 0)
	local b = confirm.boxes[2]
	confirm.input({ x = b.x + 5, y = b.y + 5, pressed = true }, 0.016)
	eq(answers[1], "stay")
end)

return T
