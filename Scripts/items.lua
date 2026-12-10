local Items = {}

local Key = {
    name = "Name_126_D03100674B3BD75EEF9FD9A1E4F9CC34",
    actions = "InventoryActions_112_685EE89C49954FBB235025AD602B3208",
    action = "InventoryActions_11_09EA4A134331DF405C8B59A59F4D242C",
    consumable = "ConsumableDetails_77_3E970B0D497E2A71D3B074A210E6F3F1",
    canConsume = "CanConsume_1_F33B573C44E7F10E734CE98A8F8B397B",
    health = "Health_4_58F2B2E648683BE1B8D783B5F9DE5F26",
    hunger = "Hunger_9_0D90519F43945DD23F8A98A10994E8C6",
    thirst = "Thirst_10_D9ED71A24C1DAC5DFF4104823F0A5337",
    ui = "UIDetails_63_DCA69CE34B9042F4D9EA6C862C26A705",
    icon = "QuickSlotIcon_6_8F55469A4AFC1173708BB6B10A469E4B",
    occupied = "Occupied_7_0F396F8C4E8A3B8E24C3BF9D4E366AAC",
    root = "RootIndex_4_31C49987405FF01267287D9E3381FC5E",
    cell = "SelfIndex_2_277281E743D41F5A7B4963B58ABB6819",
    item = "Item_10_95D912F14C7740665FD844AF7EA87327",
    id = "ID_2_84C2CB8945979246059C568DCD463423",
    amount = "Amount_5_62DB2267439500D86A52E0B2266494D2",
    bag = "MasterInventory_8_17FFB7D341FAF2689C1BABA12E3BA9F5",
    equipped = "Item_9_08D0FEA54FF8147DD55DE08559E54FAB",
    slotInventory = "InvComponent_5_A1D58E004822DA933B61B28C627EDF23",
    slotIndex = "Index_4_ABD9C3F64229CF5D88D6FC8CCDD577B6",
}
Items.CONSUME = 4
Items.CATEGORIES = { Food_ = "food", Drink_ = "drink", Consumable_ = "meds" }
local EQUIPMENT = {
    "TacticalRigEquipmentSlot", "ShirtEquipmentSlot", "PantsEquipmentSlot", "BackpackEquipmentSlot", "GlovesEquipmentSlot",
    "HelmetEquipmentSlot", "MaskEquipmentSlot", "EyewearEquipmentSlot", "ShoesEquipmentSlot",
}
local SKIPPED = { "Seeds" }

local UI = Hub.ui
local valid, try = UI.valid, UI.try
Items.valid, Items.try = valid, try

local catalog, loading = nil, nil

local function category(id)
    local prefix = id:match("^(%a+_)")
    return prefix and Items.CATEGORIES[prefix]
end

local function startCatalog()
    local instance = FindFirstOf("BP_SGKGameInstance_C")
    if not valid(instance) then return false end
    local pending = {}
    pcall(function()
        instance.CachedItemIDToDetailsIndex:ForEach(function(key, value)
            local id = key:get():ToString()
            if category(id) then pending[#pending + 1] = { id, value:get() + 1 } end
        end)
    end)
    if #pending == 0 then return false end
    loading = { instance = instance, pending = pending, position = 1, found = {} }
    return true
end

local function skipped(id)
    for _, word in ipairs(SKIPPED) do
        if id:find(word, 1, true) then return true end
    end
    return false
end

local function readRow(id, row)
    local details = try(function() return row[Key.consumable] end)
    if not details or try(function() return details[Key.canConsume] end) ~= true or skipped(id) then return nil end
    local consumes = false
    pcall(function()
        row[Key.actions]:ForEach(function(_, wrapped)
            if wrapped:get()[Key.action] == Items.CONSUME then consumes = true end
        end)
    end)
    if not consumes then return nil end
    local entry = {
        id = id, category = category(id),
        name = try(function() return row[Key.name]:ToString() end) or id,
        health = try(function() return details[Key.health] end) or 0,
        hunger = try(function() return details[Key.hunger] end) or 0,
        thirst = try(function() return details[Key.thirst] end) or 0,
        icon = try(function() return row[Key.ui][Key.icon] end),
    }
    if entry.health <= 0 and entry.hunger <= 0 and entry.thirst <= 0 and entry.category ~= "meds" then return nil end
    return entry
end

function Items.warm(budget)
    if catalog then return true end
    if not loading and not startCatalog() then return false end
    local work = loading
    if not valid(work.instance) then
        loading = nil
        return false
    end
    local details = try(function() return work.instance.CachedItemDetails end)
    if not details then return false end
    local last = math.min(#work.pending, work.position + budget - 1)
    for index = work.position, last do
        local id, position = work.pending[index][1], work.pending[index][2]
        local row = try(function() return details[position] end)
        local entry = row and readRow(id, row)
        if entry then work.found[id] = entry end
    end
    work.position = last + 1
    if work.position <= #work.pending then return false end
    catalog, loading = work.found, nil
    return true
end

function Items.get(id)
    return catalog and catalog[id]
end

function Items.count()
    local total = 0
    for _ in pairs(catalog or {}) do total = total + 1 end
    return total
end

function Items.icon(entry)
    if entry and valid(entry.icon) then return entry.icon end
end

function Items.bags(player)
    local list, seen = {}, {}
    local function add(inventory)
        if valid(inventory) and not seen[inventory:GetAddress()] then
            seen[inventory:GetAddress()] = true
            list[#list + 1] = inventory
        end
    end
    add(player)
    for _, name in ipairs(EQUIPMENT) do
        add(try(function() return player[name][Key.equipped][Key.bag] end))
    end
    return list
end

function Items.scanBag(inventory, found)
    if not valid(inventory) then return end
    pcall(function()
        inventory.Inventory:ForEach(function(_, wrapped)
            local slot = wrapped:get()
            if slot[Key.occupied] and slot[Key.root] == slot[Key.cell] then
                local data = slot[Key.item]
                local id = data[Key.id]:ToString()
                local entry = catalog and catalog[id]
                if entry then
                    local amount = tonumber(data[Key.amount]) or 1
                    local record = found[id]
                    if not record then
                        record = { id = id, entry = entry, amount = 0, places = {} }
                        found[id] = record
                    end
                    record.amount = record.amount + amount
                    record.places[#record.places + 1] = { inventory = inventory, index = slot[Key.cell], amount = amount }
                end
            end
        end)
    end)
end

function Items.carried(player, id)
    local found = {}
    for _, bag in ipairs(Items.bags(player)) do Items.scanBag(bag, found) end
    return found[id]
end

function Items.use(player, place)
    if not valid(player) or not valid(place.inventory) then return false end
    local slot = { [Key.slotInventory] = place.inventory, [Key.slotIndex] = place.index }
    return pcall(function() player:ServerUseItemAction(slot, Items.CONSUME) end)
end

return Items
