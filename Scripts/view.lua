local View = {}

local UI = Hub.ui
local valid, try = UI.valid, UI.try

local VISIBLE, COLLAPSED, SELF_ONLY, PASS_THROUGH = 0, 1, 4, 3
local CENTER, JUSTIFY_CENTER = 2, 1
local TOP_LAYER, LABEL_SHARE, PICKED_SCALE, EMPTY_OPACITY, RING_SHARE = 1000, 1.5, 1.15, 0.35, 0.94
local PICKED_COLOR = { R = 0.95, G = 0.8, B = 0.45, A = 1 }
local PICKED_FILL = { R = 0.95, G = 0.8, B = 0.45, A = 0.35 }
local SKIP = { CloseButton = true, IMG_ClickDetection = true }

local state = { built = nil, building = nil }

local function template()
    for _, wheel in ipairs(FindAllOf("BP_QuickSlotWheelMenu_C") or {}) do
        local name = valid(wheel) and (try(function() return wheel:GetFullName() end) or "") or ""
        local root = name:find("/Engine/Transient", 1, true) and not name:find("Default__", 1, true) and UI.treeRoot(wheel)
        if root then return root end
    end
end

local function isButton(widget)
    return UI.className(widget):find("^BP_QuickSlotWheelMenuButton") ~= nil
end

local function firstButton(root)
    local pending = { root }
    while #pending > 0 do
        local widget = table.remove(pending, 1)
        if isButton(widget) then return widget end
        for _, child in ipairs(UI.children(widget)) do pending[#pending + 1] = child end
    end
end

local function override(sizeBox)
    local width = try(function() return sizeBox.WidthOverride end)
    if type(width) == "number" and width > 0 then return width end
end

local function setFontScale(block, share)
    local font = UI.structValue(block, "Font", "font")
    if not font then return end
    pcall(function()
        font.Size = math.max(1, math.floor(font.Size * share + 0.5))
        block:SetFont(font)
    end)
end

local function mount(hud, widget)
    local canvas = UI.treeRoot(hud)
    local slot = valid(canvas) and try(function() return canvas:AddChildToCanvas(widget) end)
    if not valid(slot) then return nil end
    pcall(function()
        slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
        slot:SetAlignment({ X = 0.5, Y = 0.5 })
        slot:SetAutoSize(true)
        slot:SetZOrder(TOP_LAYER)
    end)
    return slot
end

local function buildBase(work)
    local source = template()
    if not source then return false end
    local root, map = UI.clone(source, work.hud, {
        skip = function(widget, name) return SKIP[name] or isButton(widget) end,
    })
    local ring = map.OV_MainOverlay
    if not valid(root) or not valid(ring) then return false end
    pcall(function() root:SetVisibility(COLLAPSED) end)
    if not mount(work.hud, root) then return false end
    work.root, work.ring, work.button = root, ring, firstButton(source)
    work.size = override(map.SB_SizeBox) or override(root) or 350
    return valid(work.button)
end

local function addCentered(ring, widget)
    local slot = try(function() return ring:AddChildToOverlay(widget) end)
    if valid(slot) then
        pcall(function()
            slot:SetHorizontalAlignment(CENTER)
            slot:SetVerticalAlignment(CENTER)
        end)
    end
    return slot
end

local function buildButton(work)
    local copy, map = UI.clone(work.button, work.hud)
    if not valid(copy) or not addCentered(work.ring, copy) then return false end
    for _, name in ipairs({ "BP_QuickSlotNumber", "Tint" }) do
        if valid(map[name]) then pcall(function() map[name]:SetVisibility(COLLAPSED) end) end
    end
    work.buttonSize = work.buttonSize or override(map.QuickSlotSizeBox) or 80
    work.buttons[#work.buttons + 1] = {
        widget = copy, icon = map.ItemIcon, amount = map.AmountText, frame = map.Border_149,
        frameColor = UI.structValue(map.Border_149, "BrushColor", "color"),
        fill = map.BackroundColor, fillColor = UI.structValue(map.BackroundColor, "ColorAndOpacity", "color"),
    }
    if not work.labelSource then work.labelSource = map.AmountText end
    return true
end

local function buildLabel(work)
    local block = UI.make(work.hud, "TextBlock")
    if not valid(block) then return false end
    UI.copyStyle(block, work.labelSource)
    setFontScale(block, LABEL_SHARE)
    pcall(function()
        block:SetJustification(JUSTIFY_CENTER)
        block:SetAutoWrapText(true)
        block:SetVisibility(PASS_THROUGH)
    end)
    UI.setText(block, "")
    local box = UI.make(work.hud, "SizeBox")
    if not valid(box) then return false end
    pcall(function() box:SetWidthOverride(work.size - 2 * work.buttonSize) end)
    pcall(function() box:AddChild(block) end)
    if not addCentered(work.ring, box) then return false end
    work.label = block
    return true
end

function View.step(hud, wanted)
    if state.built then
        if valid(state.built.root) and valid(state.built.hud) and state.built.hud:GetAddress() == hud:GetAddress() then
            if #state.built.buttons < wanted then return buildButton(state.built) and false end
            return true
        end
        View.destroy()
    end
    local work = state.building
    if not work or not valid(work.hud) or work.hud:GetAddress() ~= hud:GetAddress() then
        work = { hud = hud, buttons = {}, stage = 1 }
        state.building = work
    end
    if work.stage == 1 then
        if buildBase(work) then work.stage = 2 end
        return false
    end
    if #work.buttons < wanted then
        buildButton(work)
        return false
    end
    if buildLabel(work) then
        state.built, state.building = work, nil
        return true
    end
    return false
end

function View.capacity()
    return state.built and valid(state.built.root) and #state.built.buttons or 0
end

local function place(built, count)
    local radius = (built.size - built.buttonSize) / 2 * RING_SHARE
    local scale = math.min(1, (2 * math.pi * radius / count) / (built.buttonSize * 1.1))
    for index, button in ipairs(built.buttons) do
        if index <= count then
            local angle = (index - 1) * 2 * math.pi / count
            button.offset = { X = radius * math.sin(angle), Y = -radius * math.cos(angle) }
            pcall(function()
                button.widget:SetRenderTranslation(button.offset)
                button.widget:SetVisibility(SELF_ONLY)
            end)
            button.scale = scale
        else
            pcall(function() button.widget:SetVisibility(COLLAPSED) end)
        end
    end
end

local function setPicked(button, picked)
    local scale = (button.scale or 1) * (picked and PICKED_SCALE or 1)
    pcall(function() button.widget:SetRenderScale({ X = scale, Y = scale }) end)
    local color = picked and PICKED_COLOR or button.frameColor
    if color and valid(button.frame) then pcall(function() button.frame:SetBrushColor(color) end) end
    local fill = picked and PICKED_FILL or button.fillColor
    if fill and valid(button.fill) then pcall(function() button.fill:SetColorAndOpacity(fill) end) end
end

function View.fill(slots, count, iconOf)
    local built = state.built
    if not built then return end
    place(built, count)
    for index = 1, count do
        local button, record = built.buttons[index], slots[index]
        if button then
            local icon = record and iconOf(record)
            if icon and valid(button.icon) then
                pcall(function()
                    button.icon:SetBrushFromTexture(icon, false)
                    button.icon:SetVisibility(PASS_THROUGH)
                end)
            elseif valid(button.icon) then
                pcall(function() button.icon:SetVisibility(COLLAPSED) end)
            end
            UI.setText(button.amount, record and tostring(record.amount) or "")
            pcall(function() button.widget:SetRenderOpacity(record and 1 or EMPTY_OPACITY) end)
            setPicked(button, false)
        end
    end
end

function View.pick(previous, current, text)
    local built = state.built
    if not built then return end
    if previous and built.buttons[previous] then setPicked(built.buttons[previous], false) end
    if current and built.buttons[current] then setPicked(built.buttons[current], true) end
    UI.setText(built.label, text or "")
end

-- WHY: the wheel already sits above these (ZOrder), but its backdrop and empty slots are see-through, so the prompt
-- text read through it; fading the prompt keeps the game's widgets in place while the wheel is open.
local PROMPTS = { "BP_InteractionContextMenu", "BP_ItemName" }

local function fadePrompts(built, hidden)
    for _, field in ipairs(PROMPTS) do
        local widget = valid(built.hud) and try(function() return built.hud[field] end)
        if valid(widget) then
            if hidden and built.faded[field] == nil then
                built.faded[field] = try(function() return widget:GetRenderOpacity() end) or 1
                pcall(function() widget:SetRenderOpacity(0) end)
            elseif not hidden and built.faded[field] ~= nil then
                local opacity = built.faded[field]
                pcall(function() widget:SetRenderOpacity(opacity) end)
                built.faded[field] = nil
            end
        end
    end
end

function View.show(visible)
    local built = state.built
    if not built then return end
    if valid(built.root) then pcall(function() built.root:SetVisibility(visible and SELF_ONLY or COLLAPSED) end) end
    built.faded = built.faded or {}
    fadePrompts(built, visible)
end

function View.visible()
    local built = state.built
    return built ~= nil and valid(built.root) and try(function() return built.root:IsVisible() end) == true
end

function View.destroy()
    if state.built and state.built.faded then fadePrompts(state.built, false) end
    for _, work in ipairs({ state.built, state.building }) do
        if work and valid(work.root) then pcall(function() work.root:RemoveFromParent() end) end
    end
    state.built, state.building = nil, nil
end

function View.offset(index)
    local button = state.built and state.built.buttons[index]
    return button and button.offset
end

function View.debug()
    local built = state.built
    return { built = built ~= nil, buttons = built and #built.buttons or 0, size = built and built.size, visible = View.visible() }
end

return View
