-- Pieces shared by the RV Interior admin windows (Room Manager, Vehicle Manager and
-- Custom Link): colours, permission checks, room type helpers and list drawing. Sizes and
-- text measuring come from ARIS.ClientUI (ARIS_Client_UI_Utilities.lua), which every ARIS window uses.

require "ARIS_Client_UI_Utilities"
require "ISUI/ISScrollingListBox"
require "ISUI/ISModalDialog"

ARIS.AdminUI = ARIS.AdminUI or {}

ARIS.AdminUI.textPad = 10          -- ISScrollingListBox draws column headers 10px into the column
ARIS.AdminUI.scrollbarWidth = 17

ARIS.AdminUI.colors = {
    text = {r = 0.92, g = 0.92, b = 0.92, a = 1},
    dim = {r = 0.6, g = 0.63, b = 0.7, a = 1},
    free = {r = 0.45, g = 0.85, b = 0.45, a = 1},
    used = {r = 1.0, g = 0.72, b = 0.3, a = 1},
    bad = {r = 1.0, g = 0.38, b = 0.32, a = 1},
    accent = {r = 0.55, g = 0.78, b = 1.0, a = 1},
    panel = {r = 0.06, g = 0.06, b = 0.1, a = 0.94},          -- same as the RV dashboard
    panelBorder = {r = 0.25, g = 0.35, b = 0.5, a = 0.9},
    select = {r = 0.25, g = 0.45, b = 0.75, a = 0.4},
    hover = {r = 1, g = 1, b = 1, a = 0.08},
}

function ARIS.AdminUI.isSinglePlayer()
    return not isClient() and not isServer()
end

-- Same permission the server asks for to link and unlink rooms and to change vehicles
function ARIS.AdminUI.canOpen(playerObj)
    if ARIS.AdminUI.isSinglePlayer() then return true end
    return playerObj ~= nil and playerObj:getRole() ~= nil and playerObj:getRole():hasCapability(Capability.ManipulateVehicle)
end

-- Same permission the server asks for to run /teleportto
function ARIS.AdminUI.canTeleport(playerObj)
    if ARIS.AdminUI.isSinglePlayer() then return true end
    return playerObj ~= nil and playerObj:getRole() ~= nil and playerObj:getRole():hasCapability(Capability.TeleportToCoordinates)
end

---------------------------------------------------------------------------------------
-- Room types
---------------------------------------------------------------------------------------

-- Room size of a lot class: roomWidth x roomHeight, or measured from its first room
function ARIS.AdminUI.getRoomSize(lot)
    if not lot then return nil, nil end
    if lot.roomWidth and lot.roomHeight then return lot.roomWidth, lot.roomHeight end
    local room = lot.rooms and lot.rooms[1]
    if room then return room.ex - room.sx + 1, room.ey - room.sy + 1 end
    return nil, nil
end

function ARIS.AdminUI.getRoomCount(lotClass)
    local lot = ARIS.lots[lotClass]
    return lot and lot.rooms and #lot.rooms or 0
end

function ARIS.AdminUI.getSizeText(lotClass)
    local w, h = ARIS.AdminUI.getRoomSize(ARIS.lots[lotClass])
    return w and (w .. "x" .. h) or "-"
end

-- Every room type: the lot classes of the loaded maps, plus any class that vehicles are
-- set to use but no map defines. Sorted by vehicle type, then room area:
-- ambulance 3x3, ambulance 3x4, bus 3x7, caravan 3x5, ...
function ARIS.AdminUI.getSortedClasses()
    local seen = {}
    local classes = {}
    for lotClass, _ in pairs(ARIS.lots) do
        seen[lotClass] = true
        table.insert(classes, lotClass)
    end
    for _, lotClass in pairs(ARIS.vehiclesData or {}) do
        if not seen[lotClass] then
            seen[lotClass] = true
            table.insert(classes, lotClass)
        end
    end

    local keys = {}
    for _, lotClass in ipairs(classes) do
        local typeName = lotClass:gsub("^%d+x%d+", "")
        if typeName == "" then typeName = lotClass end
        local w, h = ARIS.AdminUI.getRoomSize(ARIS.lots[lotClass])
        keys[lotClass] = { typeName = typeName, area = (w or 0) * (h or 0) }
    end
    table.sort(classes, function(a, b)
        local ka, kb = keys[a], keys[b]
        if ka.typeName ~= kb.typeName then return ka.typeName < kb.typeName end
        if ka.area ~= kb.area then return ka.area < kb.area end
        return a < b
    end)
    return classes
end

-- Vehicle script names per lot class, sorted
function ARIS.AdminUI.getVehiclesByClass()
    local byClass = {}
    for vehicleName, lotClass in pairs(ARIS.vehiclesData or {}) do
        byClass[lotClass] = byClass[lotClass] or {}
        table.insert(byClass[lotClass], vehicleName)
    end
    for _, names in pairs(byClass) do
        table.sort(names)
    end
    return byClass
end

---------------------------------------------------------------------------------------
-- How players get into a room type
---------------------------------------------------------------------------------------
-- A room type is entered from a seat (requiresSeat: the player sits in the vehicle), from
-- the rear (requiresTrunk: the player uses one of the vehicle parts in trunkParts), or both.

-- The vehicle parts a room type is entered through, sorted
function ARIS.AdminUI.getEntryParts(lotClass)
    local lot = ARIS.lots[lotClass]
    local parts = {}
    if lot and lot.requiresTrunk and lot.trunkParts then
        for part, allowed in pairs(lot.trunkParts) do
            if allowed then table.insert(parts, part) end
        end
        table.sort(parts)
    end
    return parts
end

-- "Seat", "Rear door", "Seat or rear door" or "No way in"; nil for a type no map defines
function ARIS.AdminUI.getEntryText(lotClass)
    local lot = ARIS.lots[lotClass]
    if not lot then return nil end
    local seat = lot.requiresSeat
    local rear = #ARIS.AdminUI.getEntryParts(lotClass) > 0
    if seat and rear then return getText("IGUI_ARIS_Admin_EntryBoth") end
    if seat then return getText("IGUI_ARIS_Admin_EntrySeat") end
    if rear then return getText("IGUI_ARIS_Admin_EntryTrunk") end
    return getText("IGUI_ARIS_Admin_EntryNone")
end

-- The parts a room type is entered through, for a sentence: trailer types take dozens of
-- parts, so it names the first few and says how many more ("A, B, C, D, E and 22 more")
ARIS.AdminUI.entryPartsNamed = 5
function ARIS.AdminUI.getEntryPartsText(lotClass)
    local parts = ARIS.AdminUI.getEntryParts(lotClass)
    local named = {}
    for i = 1, math.min(#parts, ARIS.AdminUI.entryPartsNamed) do named[i] = parts[i] end
    local text = table.concat(named, ", ")
    if #parts > ARIS.AdminUI.entryPartsNamed then
        text = getText("IGUI_ARIS_VehAdmin_AndMore", text, #parts - ARIS.AdminUI.entryPartsNamed)
    end
    return text
end

-- Tooltip lines: how players get in, and the parts that count as the way in
function ARIS.AdminUI.getEntryTooltip(lotClass)
    local lot = ARIS.lots[lotClass]
    if not lot then return nil end
    local lines = {}
    if lot.requiresSeat then
        table.insert(lines, getText("IGUI_ARIS_Admin_EntrySeatHelp"))
    end
    local parts = ARIS.AdminUI.getEntryParts(lotClass)
    if #parts > 0 then
        table.insert(lines, getText("IGUI_ARIS_Admin_EntryTrunkHelp"))
        for _, part in ipairs(parts) do
            table.insert(lines, "    " .. part)
        end
    end
    if #lines == 0 then
        table.insert(lines, getText("IGUI_ARIS_Admin_EntryNoneHelp"))
    end
    return table.concat(lines, "\n")
end

-- Whether players can get into a room type with a vehicle model (its VehicleScript):
-- from a seat when the type allows that and the vehicle has seats, or through one of the
-- type's parts that the vehicle has. Returns true, or false and why: "noDoor" (none of
-- the parts), "noSeat" (no seats) or "noEntry" (the type has no way in at all).
function ARIS.AdminUI.canEnterWith(script, lotClass)
    local lot = ARIS.lots[lotClass]
    if not lot or not script then return true end
    if lot.requiresSeat and script:getPassengerCount() > 0 then return true end
    if lot.requiresTrunk and lot.trunkParts then
        for i = 1, script:getPartCount() do
            if lot.trunkParts[script:getPart(i - 1):getId()] then return true end
        end
    end
    if #ARIS.AdminUI.getEntryParts(lotClass) > 0 then return false, "noDoor" end
    if lot.requiresSeat then return false, "noSeat" end
    return false, "noEntry"
end

---------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------

-- A list for an admin window: small font, column headers, our row drawing
function ARIS.AdminUI.createList(window, x, y, w, h, layout, columns, drawRow, onSelect)
    local list = ISScrollingListBox:new(x, y, w, h)
    list:initialise()
    list:instantiate()
    list.font = UIFont.Small
    list.fontHgt = layout.fontS
    list.itemheight = layout.rowH
    list.drawBorder = true
    list.adminWindow = window
    list.doDrawItem = drawRow
    list:setOnMouseDownFunction(window, onSelect)
    local cx = 0
    for _, col in ipairs(columns) do
        list:addColumn(col.name, cx, col.id)
        cx = cx + col.width
    end
    return list
end

-- A column for computeLayout: header text, width to fit it and sampleWidth, optional id
function ARIS.AdminUI.column(key, sampleWidth, id)
    local name = getText(key)
    return { name = name, width = math.max(ARIS.ClientUI.measure(UIFont.Small, name), sampleWidth) + ARIS.AdminUI.textPad * 2, id = id }
end

function ARIS.AdminUI.columnsWidth(columns)
    local width = 0
    for _, col in ipairs(columns) do width = width + col.width end
    return width + ARIS.AdminUI.scrollbarWidth
end

-- Drops columns by id, in the order given, until they fit in width
function ARIS.AdminUI.dropColumnsToFit(columns, width, ids)
    for _, id in ipairs(ids) do
        if ARIS.AdminUI.columnsWidth(columns) <= width then return end
        for i, col in ipairs(columns) do
            if col.id == id then
                table.remove(columns, i)
                break
            end
        end
    end
end

function ARIS.AdminUI.drawRowBackground(list, y, item)
    local h = list.itemheight
    local c
    if list.selected == item.index then
        c = ARIS.AdminUI.colors.select
    elseif list.mouseoverselected == item.index and list:isMouseOver() and not list:isMouseOverScrollBar() then
        c = ARIS.AdminUI.colors.hover
    end
    if c then
        list:drawRect(0, y, list:getWidth(), h - 1, c.a, c.r, c.g, c.b)
    end
    list:drawRectBorder(0, y, list:getWidth(), h, 0.3, list.borderColor.r, list.borderColor.g, list.borderColor.b)
end

-- column is the column's position, or its id (lists can leave some columns out); a
-- column that isn't shown draws nothing. With fit, text too long for the column is cut.
function ARIS.AdminUI.drawCell(list, column, y, text, color, fit)
    local index = column
    if type(column) == "string" then
        index = nil
        for i, c in ipairs(list.columns) do
            if c.id == column then index = i break end
        end
    end
    local col = index and list.columns[index]
    if not col then return end
    if fit then
        local nextCol = list.columns[index + 1]
        local right = nextCol and nextCol.size or (list:getWidth() - ARIS.AdminUI.scrollbarWidth)
        text = ARIS.ClientUI.fitText(list.font, text, right - col.size - ARIS.AdminUI.textPad * 2)
    end
    local textY = y + (list.itemheight - list.fontHgt) / 2
    list:drawText(text, col.size + ARIS.AdminUI.textPad, textY, color.r, color.g, color.b, color.a, list.font)
end

-- Stat tiles across the top of a window: { { key = text key, value = "12", color = ... } }.
-- Returns the x just past the last tile.
function ARIS.AdminUI.drawTiles(window, x, y, tiles, layout)
    for _, tile in ipairs(tiles) do
        local label = getText(tile.key)
        local w = ARIS.AdminUI.tileWidth(label, tile.value, layout)
        local p = ARIS.AdminUI.colors.panel
        local b = ARIS.AdminUI.colors.panelBorder
        window:drawRect(x, y, w, layout.summaryH, p.a, p.r, p.g, p.b)
        window:drawRectBorder(x, y, w, layout.summaryH, b.a, b.r, b.g, b.b)
        local d = ARIS.AdminUI.colors.dim
        window:drawText(label, x + layout.pad, y + math.floor(layout.pad / 2), d.r, d.g, d.b, 1, UIFont.Small)
        window:drawText(tile.value, x + layout.pad, y + math.floor(layout.pad / 2) + layout.fontS, tile.color.r, tile.color.g, tile.color.b, 1, UIFont.Medium)
        x = x + w + layout.pad
    end
    return x
end

function ARIS.AdminUI.tileWidth(label, value, layout)
    return math.max(ARIS.ClientUI.measure(UIFont.Small, label), ARIS.ClientUI.measure(UIFont.Medium, value)) + layout.pad * 2
end

-- A button in a window's top bar, placed to the left of x (its right edge)
function ARIS.AdminUI.addTopButton(window, right, y, h, textKey, onClick, tooltipKey)
    local button = ISButton:new(0, y, 0, h, getText(textKey), window, onClick)
    button:initialise()
    button:instantiate()
    button:setWidthToTitle(ARIS.ClientUI.buttonMinWidth)
    button:setX(right - button.width)
    if tooltipKey then button:setTooltip(getText(tooltipKey)) end
    window:addChild(button)
    return button
end

-- Yes/No question in the middle of the screen; onYes(target) runs on Yes
function ARIS.AdminUI.confirm(playerNum, message, target, onYes)
    local width, height = ARIS.ClientUI.scale(300), ARIS.ClientUI.scale(120)
    local x, y = ARIS.ClientUI.centerOnScreen(width, height)
    local modal = ISModalDialog:new(x, y, width, height, message, true, target,
        function(t, button)
            if button.internal == "YES" then onYes(t) end
        end, playerNum)
    modal:initialise()
    modal:addToUIManager()
    return modal
end
