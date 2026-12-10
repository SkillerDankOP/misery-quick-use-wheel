local Items = require("items")
local View = require("view")

local TAG = "[MiseryWheel] "
local function log(message) print(TAG .. message .. "\n") end
local valid, try = Items.valid, Items.try

local T = Hub.translate({
    ru = {
        ["Quick Use Wheel"] = "Колесо быстрого использования",
        ["Hold a key for a radial menu of the food, drinks and meds in your bags; release it over one to use it."] = "Удерживайте клавишу, чтобы открыть колесо с едой, напитками и медикаментами из ваших сумок; отпустите над нужным, чтобы использовать.",
        ["Hold to open the wheel"] = "Удерживать для колеса",
        ["Slots"] = "Ячейки",
        ["Shown"] = "Показывать",
        ["Food"] = "Еда",
        ["Drinks"] = "Напитки",
        ["Meds"] = "Медикаменты",
        ["Favourites"] = "Избранное",
        ["Pinned favourites"] = "Закреплённые предметы",
        ["Clear"] = "Очистить",
        ["Right-click an item in your bags and choose PIN TO WHEEL to keep it first on the wheel in this save."] = "Нажмите правой кнопкой на предмет в сумке и выберите ЗАКРЕПИТЬ В КОЛЕСЕ, чтобы он стоял первым в этом сохранении.",
        ["PIN TO WHEEL"] = "ЗАКРЕПИТЬ В КОЛЕСЕ",
        ["UNPIN FROM WHEEL"] = "ОТКРЕПИТЬ ОТ КОЛЕСА",
        ["Pinned to the wheel: %s"] = "Закреплено в колесе: %s",
        ["Unpinned: %s"] = "Откреплено: %s",
        ["Pinned favourites cleared"] = "Закреплённые предметы очищены",
        ["Nothing to eat, drink or heal with in your bags"] = "В сумках нечего съесть, выпить или применить",
        ["%+d food"] = "%+d еда",
        ["%+d water"] = "%+d вода",
        ["%+d health"] = "%+d здоровье",
        ["pinned"] = "закреплено",
    },
})

local settings = Hub.settings({
    title = "Quick Use Wheel",
    description = "Hold a key for a radial menu of the food, drinks and meds in your bags; release it over one to use it.",
    translate = T,
    { key = "wheelKey", label = "Hold to open the wheel", type = "keybind", default = "X" },
    { key = "slots", label = "Slots", type = "number", min = 4, max = 12, step = 1, default = 8 },
    { key = "food", label = "Food", type = "toggle", default = true, group = "Shown" },
    { key = "drink", label = "Drinks", type = "toggle", default = true, group = "Shown" },
    { key = "meds", label = "Meds", type = "toggle", default = true, group = "Shown" },
    {
        key = "clearPins", label = "Pinned favourites", type = "button", text = "Clear", confirm = true, group = "Favourites",
        description = "Right-click an item in your bags and choose PIN TO WHEEL to keep it first on the wheel in this save.",
    },
})

local ENGINE_NAMES = {
    ZERO = "Zero", ONE = "One", TWO = "Two", THREE = "Three", FOUR = "Four", FIVE = "Five", SIX = "Six", SEVEN = "Seven", EIGHT = "Eight", NINE = "Nine",
    NUM_ZERO = "NumPadZero", NUM_ONE = "NumPadOne", NUM_TWO = "NumPadTwo", NUM_THREE = "NumPadThree", NUM_FOUR = "NumPadFour",
    NUM_FIVE = "NumPadFive", NUM_SIX = "NumPadSix", NUM_SEVEN = "NumPadSeven", NUM_EIGHT = "NumPadEight", NUM_NINE = "NumPadNine",
    MULTIPLY = "Multiply", ADD = "Add", SUBTRACT = "Subtract", DECIMAL = "Decimal", DIVIDE = "Divide",
    INS = "Insert", DEL = "Delete", HOME = "Home", END = "End", PAGE_UP = "PageUp", PAGE_DOWN = "PageDown",
    LEFT_ARROW = "Left", UP_ARROW = "Up", RIGHT_ARROW = "Right", DOWN_ARROW = "Down",
    TAB = "Tab", RETURN = "Enter", SPACE = "SpaceBar", PAUSE = "Pause",
    OEM_ONE = "Semicolon", OEM_PLUS = "Equals", OEM_COMMA = "Comma", OEM_MINUS = "Hyphen", OEM_PERIOD = "Period", OEM_TWO = "Slash",
    OEM_THREE = "Tilde", OEM_FOUR = "LeftBracket", OEM_FIVE = "Backslash", OEM_SIX = "RightBracket", OEM_SEVEN = "Apostrophe",
    MIDDLE_MOUSE_BUTTON = "MiddleMouseButton", XBUTTON_ONE = "ThumbMouseButton", XBUTTON_TWO = "ThumbMouseButton2",
}
local CATEGORY_ORDER = { food = 1, drink = 2, meds = 3 }
local SETTING_OF = { food = "food", drink = "drink", meds = "meds" }
local DEADZONE, REACH, BUILD_MS, COMMAND_MS, VERIFY_MS, CATALOG_STEP, SLOW_MS, CHECK_FRAMES = 10, 40, 100, 500, 600, 12, 4, 6

local state = { open = nil, keys = {}, pins = { slot = false, list = {} }, slowest = 0, lastUse = nil, lastBlocked = nil }

local function player()
    local inventory = Hub.player()
    if valid(inventory) then return inventory end
end

local function controllerOf(inventory)
    local pawn = inventory and try(function() return inventory.SGKCharacter end)
    local controller = valid(pawn) and try(function() return pawn.Controller end)
    if valid(controller) then return controller end
end

local function engineKey(combo)
    if not combo or combo == "" then return nil end
    local cached = state.keys[combo]
    if cached ~= nil then return cached or nil end
    local name = combo:match("%+(.+)$") or combo
    local engine = ENGINE_NAMES[name] or ((name:match("^%u$") or name:match("^F%d+$")) and name)
    cached = engine and { KeyName = FName(engine) } or false
    state.keys[combo] = cached
    return cached or nil
end

local function keyHeld(controller)
    local key = engineKey(settings.wheelKey)
    if not key then return false end
    return try(function() return controller:IsInputKeyDown(key) end) == true
end

local function saveSlot()
    local slot = Hub.slot()
    return slot and (slot:gsub("[^%w_%-]", "_")) or nil
end

local function loadPins()
    local slot = saveSlot()
    if state.pins.slot == slot then return state.pins.list end
    local list = {}
    if slot then
        for line in (Hub.readData("pins-" .. slot .. ".txt") or ""):gmatch("[^\r\n]+") do
            local id = line:match("^%s*(.-)%s*$")
            if id ~= "" then list[#list + 1] = id end
        end
    end
    state.pins = { slot = slot, list = list }
    return list
end

local function pinned(id)
    for index, pin in ipairs(loadPins()) do
        if pin == id then return index end
    end
end

local function savePins()
    local slot = state.pins.slot
    if not slot then return false end
    return Hub.writeData("pins-" .. slot .. ".txt", table.concat(state.pins.list, "\n") .. "\n")
end

local function setPinned(id, wanted)
    local list = loadPins()
    local at = pinned(id)
    if wanted and not at then
        list[#list + 1] = id
    elseif not wanted and at then
        table.remove(list, at)
    else
        return
    end
    savePins()
    local entry = Items.get(id)
    Hub.notify(T(wanted and "Pinned to the wheel: %s" or "Unpinned: %s", entry and entry.name or id))
end

local function blocked(inventory, opened)
    if not inventory then return "no player" end
    local screen = Hub.layout.screen()
    if not screen.ready then return "no hud" end
    if screen.paused then return "paused" end
    if screen.inventory then return "inventory open" end
    if screen.fullscreen and not opened then return "full-screen view open" end
    if Hub.modal.isOpen() then return "dialog open" end
    if try(function() return inventory.UIOpen end) == true then return "menu open" end
    local hud = screen.hud
    local dialog = valid(hud) and try(function() return hud.BP_AreYouSureMenu end)
    if valid(dialog) and try(function() return dialog:IsVisible() end) == true then return "dialog open" end
    for _, wheel in ipairs(state.gameWheels or {}) do
        if valid(wheel) and try(function() return wheel:IsVisible() end) == true then return "game wheel open" end
    end
    if (try(function() return inventory.CurrentHealth end) or 1) <= 0 then return "dead" end
end

local function effectText(entry)
    local parts = {}
    if entry.hunger ~= 0 then parts[#parts + 1] = T("%+d food", math.floor(entry.hunger + 0.5)) end
    if entry.thirst ~= 0 then parts[#parts + 1] = T("%+d water", math.floor(entry.thirst + 0.5)) end
    if entry.health ~= 0 then parts[#parts + 1] = T("%+d health", math.floor(entry.health + 0.5)) end
    return table.concat(parts, "  ")
end

local function labelFor(record)
    if not record then return "" end
    local text = record.entry.name
    local effects = effectText(record.entry)
    if effects ~= "" then text = text .. "\n" .. effects end
    if pinned(record.id) then text = text .. "\n(" .. T("pinned") .. ")" end
    return text
end

local function arrange(found, count)
    local slots, used = {}, {}
    for _, id in ipairs(loadPins()) do
        local record = found[id]
        if record and #slots < count then
            slots[#slots + 1] = record
            used[id] = true
        end
    end
    local rest = {}
    for id, record in pairs(found) do
        if not used[id] and settings[SETTING_OF[record.entry.category]] then rest[#rest + 1] = record end
    end
    table.sort(rest, function(a, b)
        local ca, cb = CATEGORY_ORDER[a.entry.category] or 9, CATEGORY_ORDER[b.entry.category] or 9
        if ca ~= cb then return ca < cb end
        return a.entry.name < b.entry.name
    end)
    for _, record in ipairs(rest) do
        if #slots >= count then break end
        slots[#slots + 1] = record
    end
    return slots
end

local function sliceAt(open)
    local x, y = open.vector[1], open.vector[2]
    if x * x + y * y < DEADZONE * DEADZONE then return nil end
    local angle = math.atan(x, y) % (2 * math.pi)
    local width = 2 * math.pi / open.count
    return math.floor((angle + width / 2) / width) % open.count + 1
end

local function setPick(open, index)
    if index and not open.slots[index] then index = nil end
    if open.picked == index then return end
    View.pick(open.picked, index, open.slots and labelFor(open.slots[index]) or "")
    open.picked = index
end

local function readPlace(place, id)
    local inventory = place.inventory
    if not valid(inventory) then return false end
    local cell = try(function() return inventory.Inventory[place.index + 1] end)
    local ok = cell and try(function()
        local data = cell.Item_10_95D912F14C7740665FD844AF7EA87327
        return cell.SelfIndex_2_277281E743D41F5A7B4963B58ABB6819 == place.index
            and cell.RootIndex_4_31C49987405FF01267287D9E3381FC5E == place.index
            and cell.Occupied_7_0F396F8C4E8A3B8E24C3BF9D4E366AAC == true
            and data.ID_2_84C2CB8945979246059C568DCD463423:ToString() == id
    end)
    return ok == true
end

local function useRecord(inventory, record)
    local place
    for _, candidate in ipairs(record.places) do
        if readPlace(candidate, record.id) then place = candidate break end
    end
    if not place then
        log("skipped " .. record.id .. ": it moved before it could be used")
        state.lastUse = { id = record.id, ok = false, reason = "moved" }
        return
    end
    local before = record.amount
    if not Items.use(inventory, place) then
        log("use failed for " .. record.id)
        state.lastUse = { id = record.id, ok = false, reason = "call failed" }
        return
    end
    state.lastUse = { id = record.id, before = before, pending = true }
    ExecuteInGameThreadWithDelay(VERIFY_MS, function()
        local now = player()
        if not now then return end
        local carried = Items.carried(now, record.id)
        local after = carried and carried.amount or 0
        state.lastUse = { id = record.id, before = before, after = after, ok = after < before }
        if after < before then
            log(string.format("used %s: %d -> %d", record.id, before, after))
        else
            log(string.format("the game did not use %s (still %d)", record.id, after))
        end
    end)
end

local close

local function feed(open, deltaX, deltaY)
    local vx, vy = open.vector[1] + (tonumber(deltaX) or 0), open.vector[2] + (tonumber(deltaY) or 0)
    local length = math.sqrt(vx * vx + vy * vy)
    if length > REACH then vx, vy = vx / length * REACH, vy / length * REACH end
    open.vector[1], open.vector[2] = vx, vy
end

local function readDelta(open, controller)
    local x, y = open.deltaX, open.deltaY
    x.DeltaX, y.DeltaY = 0, 0
    pcall(function() controller:GetInputMouseDelta(x, y) end)
    feed(open, x.DeltaX, y.DeltaY)
end

local function frame()
    local open = state.open
    if not open then return end
    local started = os.clock()
    open.frames = open.frames + 1
    local controller = open.controller
    if not valid(controller) or (open.frames % CHECK_FRAMES == 0 and blocked(player(), true)) then
        close(false)
        return
    end
    local checked = os.clock()
    if open.scan then
        local scan = open.scan
        Items.scanBag(scan.bags[scan.position], scan.found)
        scan.position = scan.position + 1
        if scan.position > #scan.bags then
            open.slots, open.scan = arrange(scan.found, open.count), nil
            View.fill(open.slots, open.count, function(record) return Items.icon(record.entry) end)
            if #open.slots == 0 then View.pick(nil, nil, T("Nothing to eat, drink or heal with in your bags")) end
        end
    elseif not open.forced then
        readDelta(open, controller)
        setPick(open, sliceAt(open))
    end
    if not open.test and not keyHeld(controller) then
        close(true)
        return
    end
    local spent = (os.clock() - started) * 1000
    state.slowest = math.max(state.slowest, math.floor(spent + 0.5))
    if spent >= SLOW_MS then
        log(string.format("slow frame %.1fms: checks=%.1f %s=%.1f", spent, (checked - started) * 1000, open.scan and "scan" or "pick", (os.clock() - checked) * 1000))
    end
end

function close(use)
    local open = state.open
    if not open then return end
    state.open = nil
    if open.loop then CancelDelayedAction(open.loop) end
    local inventory = player()
    local controller = controllerOf(inventory)
    if open.ignored and controller then pcall(function() controller:SetIgnoreLookInput(false) end) end
    Hub.layout.release("wheel")
    View.show(false)
    if use and open.slots and open.picked and open.slots[open.picked] and inventory then
        useRecord(inventory, open.slots[open.picked])
    end
end

local function open(test)
    if state.open then return false end
    local inventory = player()
    local reason = blocked(inventory, false)
    state.lastBlocked = reason
    if reason then return false, reason end
    Items.warm(math.huge)
    local capacity = View.capacity()
    if capacity == 0 then return false, "wheel not built yet" end
    local controller = controllerOf(inventory)
    if not controller then return false, "no controller" end
    local count = math.min(settings.slots, capacity)
    local session = {
        test = test, count = count, vector = { 0, 0 }, slots = {}, picked = nil, frames = 0,
        controller = controller, deltaX = {}, deltaY = {},
        scan = { bags = Items.bags(inventory), position = 1, found = {} },
    }
    session.ignored = pcall(function() controller:SetIgnoreLookInput(true) end)
    state.open = session
    Hub.layout.claim("wheel")
    View.fill({}, count, function() return nil end)
    View.pick(nil, nil, "")
    View.show(true)
    session.loop = LoopInGameThreadAfterFrames(1, function() pcall(frame) end)
    return true
end

settings.onPress("wheelKey", function() open(false) end)

settings.onPress("clearPins", function()
    loadPins()
    state.pins.list = {}
    savePins()
    Hub.notify(T("Pinned favourites cleared"))
end)

local function consumable(itemId)
    local entry = Items.get(itemId)
    return entry ~= nil
end

Hub.actions.item({
    id = "pin", label = T("PIN TO WHEEL"),
    when = function(itemId) return consumable(itemId) and not pinned(itemId) end,
    run = function(itemId) setPinned(itemId, true) end,
})
Hub.actions.item({
    id = "unpin", label = T("UNPIN FROM WHEEL"),
    when = function(itemId) return pinned(itemId) ~= nil end,
    run = function(itemId) setPinned(itemId, false) end,
})

local function findGameWheels()
    local list = {}
    for _, wheel in ipairs(FindAllOf("BP_QuickSlotWheelMenu_C") or {}) do
        local name = valid(wheel) and (try(function() return wheel:GetFullName() end) or "") or ""
        if name:find("/Engine/Transient", 1, true) and not name:find("Default__", 1, true) then list[#list + 1] = wheel end
    end
    state.gameWheels = list
end

LoopInGameThreadWithDelay(BUILD_MS, function()
    if not Items.warm(CATALOG_STEP) then return end
    local inventory = player()
    local hud = inventory and try(function() return inventory.PlayerHUD end)
    if not valid(hud) then return end
    if state.hud ~= hud:GetAddress() then
        state.hud = hud:GetAddress()
        findGameWheels()
    end
    if state.open then return end
    local started = os.clock()
    local ok, problem = pcall(View.step, hud, settings.slots)
    local spent = (os.clock() - started) * 1000
    if spent >= SLOW_MS then log(string.format("slow frame %.1fms: build", spent)) end
    if not ok and not state.buildReported then
        state.buildReported = true
        log("build failed: " .. tostring(problem))
    end
end)

local COMMAND_FILE = Hub.dataPath("command.txt")
LoopInGameThreadWithDelay(COMMAND_MS, function()
    local file = io.open(COMMAND_FILE, "r")
    if not file then return end
    local command = (file:read("a") or ""):gsub("%s+$", "")
    file:close()
    os.remove(COMMAND_FILE)
    local verb, argument = command:match("^(%S+)%s*(.*)$")
    if verb == "open" then
        local ok, reason = open(true)
        log("command open: " .. (ok and "opened" or tostring(reason)))
    elseif verb == "pick" and state.open then
        local index = tonumber(argument) or 1
        local angle = (index - 1) * 2 * math.pi / state.open.count
        state.open.forced = true
        state.open.vector[1], state.open.vector[2] = REACH * math.sin(angle), REACH * math.cos(angle)
        setPick(state.open, sliceAt(state.open))
        log("command pick " .. index .. ": " .. tostring(state.open.picked))
    elseif verb == "aim" and state.open then
        local dx, dy = argument:match("^(%S+)%s+(%S+)$")
        local open = state.open
        open.forced = true
        open.vector[1], open.vector[2] = 0, 0
        for _ = 1, 4 do feed(open, (tonumber(dx) or 0) / 4, (tonumber(dy) or 0) / 4) end
        local slice = sliceAt(open)
        setPick(open, slice)
        local offset = slice and View.offset(slice)
        log(string.format("command aim %s %s: slice %s at screen offset %s", tostring(dx), tostring(dy), tostring(slice),
            offset and string.format("(%.0f, %.0f)", offset.X, offset.Y) or "none"))
    elseif verb == "release" then
        close(true)
    elseif verb == "cancel" then
        close(false)
    elseif verb == "pin" or verb == "unpin" then
        setPinned(argument, verb == "pin")
    else
        log("unknown command: " .. command)
    end
end)

Hub.events.on("load", function()
    if state.open then close(false) end
    state.pins.slot = false
end)

Hub.share({
    debug = function()
        local open = state.open
        local slots = {}
        for index, record in ipairs(open and open.slots or {}) do slots[index] = record.id .. "x" .. record.amount end
        return {
            open = open ~= nil, test = open and open.test or false, count = open and open.count or 0, slots = slots,
            picked = open and open.picked, scanning = open and open.scan ~= nil or false,
            label = open and open.picked and labelFor(open.slots[open.picked]) or "",
            lastUse = state.lastUse, lastBlocked = state.lastBlocked, catalog = Items.count(), pins = loadPins(),
            view = View.debug(), slowest = state.slowest, key = settings.wheelKey,
        }
    end,
})

Hub.onUnload(function()
    close(false)
    View.destroy()
end)
log("START")
