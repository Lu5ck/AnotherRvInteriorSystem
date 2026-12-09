-- Custom Link: an admin links one vehicle to the room of their choice.
--
-- Opened from a vehicle's admin context menu. The card along the top is the vehicle: its
-- ID, its room type, how players get in, the room it is linked to now, and anything that
-- would stop players getting in. Below it, as in the Room Manager, the room types are on
-- the left and the rooms of the selected type on the right, searchable by room number or
-- vehicle ID. The selected room's card says what linking does (whose room it takes,
-- which room this vehicle gives up) before Link to Room asks to confirm.
--
-- Linking sends the server's linkVehicleLot, the same command as before; Unlink Vehicle
-- sends unlinkVehicle. The window reads the client's copy of the database, checks it
-- once a second, and confirms the change once the server's update arrives.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISComboBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISLabel"
require "ARIS_Client_UI_Utilities"
require "ISUI/ARIS_ISAdminCommon"
require "ISUI/ARIS_ISRVInteriorAdmin"
require "ISUI/ARIS_ISRVVehicleAdmin"

ARIS.ISRVInteriorCustomLink = ISCollapsableWindow:derive("ARIS.ISRVInteriorCustomLink")

ARIS.ISRVInteriorCustomLink.allClasses = "*"          -- class data of the "All types" row
ARIS.ISRVInteriorCustomLink.scanIntervalMs = 1000     -- how often the window checks the room data
ARIS.ISRVInteriorCustomLink.pendingTimeoutMs = 5000   -- how long to wait for the server to confirm a change
ARIS.ISRVInteriorCustomLink.roomNumberDigits = 5      -- searched digits up to this long are a room number, longer a vehicle ID
ARIS.ISRVInteriorCustomLink.confirmWidth = 420        -- text width of the confirmation at 100% font size
ARIS.ISRVInteriorCustomLink.outcomeLines = 4          -- lines the room card keeps for what linking does (fewer on short screens)
ARIS.ISRVInteriorCustomLink.listRows = 12             -- rooms list height, fewer on small screens

ARIS.ISRVInteriorCustomLink.filters = {
    { data = "all", key = "IGUI_ARIS_Admin_FilterAll" },
    { data = "free", key = "IGUI_ARIS_Admin_FilterFree" },
    { data = "used", key = "IGUI_ARIS_Admin_FilterUsed" },
}

-- Status of the room this vehicle is linked to; other rooms use the Room Manager's
ARIS.ISRVInteriorCustomLink.currentStatus = { key = "IGUI_ARIS_CustomLink_StatusCurrent", color = ARIS.AdminUI.colors.accent }

-- Why players wouldn't see Enter RV on this vehicle, whatever room it is linked to
ARIS.ISRVInteriorCustomLink.problemKeys = {
    noType = "IGUI_ARIS_CustomLink_ProblemNoType",
    typeNoRooms = "IGUI_ARIS_CustomLink_ProblemNoRooms",
    noDoor = "IGUI_ARIS_VehAdmin_NoteNoDoor",
    noSeat = "IGUI_ARIS_VehAdmin_NoteNoSeat",
    noEntry = "IGUI_ARIS_VehAdmin_NoteNoEntry",
}

---------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------

-- The Enter RV option comes from the vehicle model's own room type, not from the room it
-- is linked to: players get in the way that type allows, then arrive in the linked room.
-- Returns why they couldn't, or nil: "noType" (the model has no room type),
-- "typeNoRooms" (no loaded map has rooms of its type), or the reasons of
-- ARIS.AdminUI.canEnterWith ("noDoor", "noSeat", "noEntry").
function ARIS.ISRVInteriorCustomLink.getProblem(script, ownClass)
    if not ownClass then return "noType" end
    if ARIS.AdminUI.getRoomCount(ownClass) == 0 then return "typeNoRooms" end
    local canEnter, why = ARIS.AdminUI.canEnterWith(script, ownClass)
    if not canEnter then return why end
    return nil
end

function ARIS.ISRVInteriorCustomLink.getProblemText(problem, ownClass)
    local key = ARIS.ISRVInteriorCustomLink.problemKeys[problem]
    if not key then return nil end
    return getText(key, ownClass or "", ownClass and ARIS.AdminUI.getEntryPartsText(ownClass) or "")
end

-- Search text: room and vehicle IDs only hold letters, digits and "_", so dropping
-- everything else leaves no pattern characters
function ARIS.ISRVInteriorCustomLink.cleanSearch(text)
    local cleaned = string.lower(text or ""):gsub("[^%w_]", "")
    return cleaned
end

-- Digits alone are a room number (exactly), or part of a vehicle ID when longer than a
-- room number can be; anything else is part of the room's name, e.g. "caravan_1"
function ARIS.ISRVInteriorCustomLink.roomMatches(info, filter, search)
    if filter == "free" and info.status ~= "free" then return false end
    if filter == "used" and info.status == "free" then return false end
    if search == "" then return true end
    if string.match(search, "^%d+$") then
        if #search <= ARIS.ISRVInteriorCustomLink.roomNumberDigits then
            return info.lotIndex == tonumber(search)
        end
        return info.vehicleID ~= nil and string.find(ARIS.ISRVInteriorAdmin.formatID(info.vehicleID), search, 1, true) ~= nil
    end
    return string.find(string.lower(info.lotID), search, 1, true) ~= nil
end

-- Sizes of everything in the window, measured from the current fonts
function ARIS.ISRVInteriorCustomLink.computeLayout(classes)
    local L = ARIS.ClientUI.getMetrics()      -- font heights, padding, row and control heights
    local small = UIFont.Small
    local measure = ARIS.ClientUI.measure
    local column = ARIS.AdminUI.column

    -- Room types: the name with "its type" and "linked" after it on those rows
    local widestClass = measure(small, getText("IGUI_ARIS_Admin_AllTypes"))
    local widestRoom = 0
    for _, lotClass in ipairs(classes) do
        widestClass = math.max(widestClass, measure(small, lotClass))
        widestRoom = math.max(widestRoom, measure(small, lotClass .. "_" .. math.max(1, ARIS.AdminUI.getRoomCount(lotClass))))
    end
    local tagsW = L.pad + measure(small, getText("IGUI_ARIS_CustomLink_TagOwn")) + L.pad + measure(small, getText("IGUI_ARIS_CustomLink_TagLinked"))
    local number = measure(small, "00000")
    L.classColumns = {
        column("IGUI_ARIS_Admin_ColType", widestClass + tagsW),
        column("IGUI_ARIS_Admin_ColSize", measure(small, "10x10")),
        column("IGUI_ARIS_Admin_ColFree", number),
        column("IGUI_ARIS_Admin_ColTotal", number),
    }

    -- Rooms
    local widestStatus = measure(small, getText(ARIS.ISRVInteriorCustomLink.currentStatus.key))
    for _, status in pairs(ARIS.ISRVInteriorAdmin.statuses) do
        widestStatus = math.max(widestStatus, measure(small, getText(status.key)))
    end
    local widestDate = 0
    for month = 0, 11 do
        widestDate = math.max(widestDate, measure(small, ARIS.ISRVInteriorAdmin.formatDate(1767225600 + month * 31 * 86400)))
    end
    local widestExpiry = math.max(measure(small, getText("IGUI_ARIS_Admin_TimeIn", "365d 23h")),
        measure(small, getText("IGUI_ARIS_Admin_StatusExpired")))
    L.roomColumns = {
        column("IGUI_ARIS_Admin_ColRoom", widestRoom, "room"),
        column("IGUI_ARIS_Admin_ColStatus", widestStatus, "status"),
        column("IGUI_ARIS_Admin_ColVehicle", measure(small, "0000000000000000"), "vehicle"),
        column("IGUI_ARIS_Admin_ColLastVisited", widestDate, "visited"),
        column("IGUI_ARIS_Admin_ColExpires", widestExpiry, "expires"),
    }

    local columnsWidth = ARIS.AdminUI.columnsWidth
    L.leftW = columnsWidth(L.classColumns)
    -- The room card shows three values side by side, the longest a date with its relative time
    local detailsW = 3 * (measure(small, ARIS.ISRVInteriorAdmin.formatDate(1767225600) .. " (" .. getText("IGUI_ARIS_Admin_TimeAgo", "365d 23h") .. ")") + L.pad * 2)
    L.rightW = math.max(columnsWidth(L.roomColumns), detailsW)

    local screenW, screenH = ARIS.ClientUI.getScreenSize()
    L.width = L.pad + L.leftW + L.pad + L.rightW + L.pad
    if L.width > screenW - 20 then
        L.width = screenW - 20
        L.rightW = L.width - L.pad * 3 - L.leftW
        -- Very large fonts: the room card still shows both
        ARIS.AdminUI.dropColumnsToFit(L.roomColumns, L.rightW, { "expires", "visited" })
    end

    L.titleRowH = math.max(L.fontM, L.ctrlH)
    L.gridRowH = L.fontS * 2 + math.floor(L.pad / 2)
    L.cardH = L.pad + L.titleRowH + L.pad + L.gridRowH + math.floor(L.pad / 2) + L.fontS + L.pad
    L.headerH = L.fontM + 2 + L.fontS + 2 + L.fontS

    -- Short screens with large fonts: first drop the room card's values (the selected row
    -- of the list shows them too), then keep fewer lines for what linking does, then
    -- shorten the list
    L.detailsGrid = true
    L.outcomeLines = ARIS.ISRVInteriorCustomLink.outcomeLines
    local maxH = screenH - 20
    local listRows = ARIS.ISRVInteriorCustomLink.listRows
    local minRows = 4
    local fixedH = ARIS.ISRVInteriorCustomLink.measureFixedHeight(L)
    while fixedH + minRows * L.rowH > maxH do
        if L.detailsGrid then
            L.detailsGrid = false
        elseif L.outcomeLines > 2 then
            L.outcomeLines = L.outcomeLines - 1
        elseif minRows > 3 then
            minRows = minRows - 1
        else
            break
        end
        fixedH = ARIS.ISRVInteriorCustomLink.measureFixedHeight(L)
    end
    while listRows > minRows and fixedH + listRows * L.rowH > maxH do
        listRows = listRows - 1
    end
    L.height = fixedH + listRows * L.rowH
    return L
end

-- Everything but the rooms list's rows; sets L.detailsH
function ARIS.ISRVInteriorCustomLink.measureFixedHeight(L)
    L.detailsH = L.pad + L.fontM + L.pad
        + (L.detailsGrid and (L.gridRowH + math.floor(L.pad / 2)) or 0)
        + L.outcomeLines * L.fontS + L.pad + L.ctrlH + L.pad
    return L.titleH + L.pad + L.cardH + L.pad + L.headerH + L.pad + L.ctrlH + L.pad
        + L.rowH + L.pad + L.detailsH + L.pad
end

---------------------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------------------

function ARIS.ISRVInteriorCustomLink:initialise()
    ISCollapsableWindow.initialise(self)
end

-- A button that belongs to the window but sits on one of its panels
function ARIS.ISRVInteriorCustomLink:addPanelButton(panel, x, y, textKey, onClick, tooltipKey, alignRight)
    local L = self.layout
    local button = ISButton:new(x, y, 0, L.ctrlH, getText(textKey), self, onClick)
    button:initialise()
    button:instantiate()
    button:setWidthToTitle(ARIS.ClientUI.buttonMinWidth)
    if alignRight then button:setX(x - button.width) end
    if tooltipKey then button:setTooltip(getText(tooltipKey)) end
    panel:addChild(button)
    return button
end

function ARIS.ISRVInteriorCustomLink:addPanel(x, y, w, h, drawFunction)
    local panel = ISPanel:new(x, y, w, h)
    panel:initialise()
    panel:instantiate()
    panel.backgroundColor = ARIS.AdminUI.colors.panel
    panel.borderColor = ARIS.AdminUI.colors.panelBorder
    local window = self
    panel.prerender = function(p)
        ISPanel.prerender(p)
        drawFunction(window, p)
    end
    self:addChild(panel)
    return panel
end

function ARIS.ISRVInteriorCustomLink:createChildren()
    ISCollapsableWindow.createChildren(self)
    local L = self.layout
    local top = L.titleH + L.pad

    -- The vehicle
    self.card = self:addPanel(L.pad, top, self.width - L.pad * 2, L.cardH, self.drawCard)
    local buttonY = L.pad + math.floor((L.titleRowH - L.ctrlH) / 2)
    self.btnRefresh = self:addPanelButton(self.card, self.card.width - L.pad, buttonY, "IGUI_ARIS_Admin_Refresh", self.onRefresh, "IGUI_ARIS_Admin_RefreshTooltip", true)
    self.btnVehicles = self:addPanelButton(self.card, self.btnRefresh.x - L.pad, buttonY, "IGUI_ARIS_Admin_OpenVehicleManager", self.onOpenVehicleManager, "IGUI_ARIS_CustomLink_OpenVehicleManagerTooltip", true)
    self.btnRooms = self:addPanelButton(self.card, self.btnVehicles.x - L.pad, buttonY, "IGUI_ARIS_VehAdmin_OpenRoomManager", self.onOpenRoomManager, "IGUI_ARIS_CustomLink_OpenRoomManagerTooltip", true)
    self.gridY = L.pad + L.titleRowH + L.pad
    self.btnUnlink = self:addPanelButton(self.card, self.card.width - L.pad, self.gridY + math.floor((L.gridRowH - L.ctrlH) / 2),
        "IGUI_ARIS_CustomLink_UnlinkVehicle", self.onUnlink, "IGUI_ARIS_CustomLink_UnlinkTooltip", true)
    self.btnUnlink.textColor = {r = ARIS.AdminUI.colors.bad.r, g = ARIS.AdminUI.colors.bad.g, b = ARIS.AdminUI.colors.bad.b, a = 1}

    -- Left: room types
    local bodyTop = top + L.cardH + L.pad
    self.leftX = L.pad
    self.leftTitleY = bodyTop
    local classListY = bodyTop + L.fontM + L.pad + L.rowH
    self.classList = ARIS.AdminUI.createList(self, self.leftX, classListY, L.leftW, self.height - L.pad - classListY, L,
        L.classColumns, ARIS.ISRVInteriorCustomLink.drawClassRow, self.onClassSelected)
    self:addChild(self.classList)

    -- Right: rooms of the selected type
    self.rightX = L.pad + L.leftW + L.pad
    self.headerY = bodyTop
    local text = ARIS.AdminUI.colors.text
    self.lblInfo = ISLabel:new(self.rightX, bodyTop + L.fontM + 2, L.fontS, "", text.r, text.g, text.b, 1, UIFont.Small, true)
    self.lblInfo:initialise()
    self.lblInfo:instantiate()
    self:addChild(self.lblInfo)
    self.lblNote = ISLabel:new(self.rightX, bodyTop + L.fontM + 2 + L.fontS + 2, L.fontS, "", text.r, text.g, text.b, 1, UIFont.Small, true)
    self.lblNote:initialise()
    self.lblNote:instantiate()
    self:addChild(self.lblNote)

    local filterY = bodyTop + L.headerH + L.pad
    self.filterY = filterY
    self.filterLabelX = self.rightX
    local comboX = self.rightX + ARIS.ClientUI.measure(UIFont.Small, getText("IGUI_ARIS_Admin_Show")) + L.pad
    local comboW = 0
    for _, filter in ipairs(ARIS.ISRVInteriorCustomLink.filters) do
        comboW = math.max(comboW, ARIS.ClientUI.measure(UIFont.Small, getText(filter.key)))
    end
    comboW = comboW + L.ctrlH + ARIS.AdminUI.textPad * 2
    self.filterCombo = ISComboBox:new(comboX, filterY, comboW, L.ctrlH, self, self.onFilterChange)
    self.filterCombo:initialise()
    self.filterCombo:instantiate()
    for _, filter in ipairs(ARIS.ISRVInteriorCustomLink.filters) do
        self.filterCombo:addOptionWithData(getText(filter.key), filter.data)
    end
    self:addChild(self.filterCombo)

    self.searchLabelX = comboX + comboW + L.pad * 2
    local searchX = self.searchLabelX + ARIS.ClientUI.measure(UIFont.Small, getText("IGUI_ARIS_Admin_Search")) + L.pad
    local searchW = math.max(L.ctrlH * 4, self.rightX + L.rightW - searchX)
    self.searchBox = ISTextEntryBox:new("", searchX, filterY, searchW, L.ctrlH)
    self.searchBox.font = UIFont.Small
    self.searchBox:initialise()
    self.searchBox:instantiate()
    self.searchBox:setClearButton(true)
    self.searchBox:setPlaceholderText(getText("IGUI_ARIS_CustomLink_SearchPlaceholder"))
    self.searchBox.target = self
    self.searchBox.onTextChangeFunction = ARIS.ISRVInteriorCustomLink.onSearchChange
    self:addChild(self.searchBox)

    local detailsY = self.height - L.pad - L.detailsH
    local roomListY = filterY + L.ctrlH + L.pad + L.rowH
    self.roomList = ARIS.AdminUI.createList(self, self.rightX, roomListY, L.rightW, detailsY - L.pad - roomListY, L,
        L.roomColumns, ARIS.ISRVInteriorCustomLink.drawRoomRow, self.onRoomSelected)
    self:addChild(self.roomList)

    -- The selected room, what linking to it does, and the actions
    self.details = self:addPanel(self.rightX, detailsY, L.rightW, L.detailsH, self.drawDetails)
    local actionY = L.detailsH - L.pad - L.ctrlH
    self.btnLink = self:addPanelButton(self.details, L.pad, actionY, "IGUI_ARIS_CustomLink_LinkToRoom", self.onLink)
    self.btnLink:enableAcceptColor()
    self.btnTeleport = self:addPanelButton(self.details, self.btnLink.x + self.btnLink.width + L.pad, actionY, "IGUI_ARIS_Admin_TeleportRoom", self.onTeleportRoom)
    self.noticeX = self.btnTeleport.x + self.btnTeleport.width + L.pad * 2

    self.state = self:getVehicleState()
    self:populateClasses()
    self:refreshData(true)
end

---------------------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------------------

-- Everything about the vehicle, read live. In multiplayer a vehicle only gets its ID
-- from the server, so a vehicle that never had a room has none on this client until the
-- server links it.
function ARIS.ISRVInteriorCustomLink:getVehicleState()
    local s = {}
    local vehicle = self.vehicle
    if self.pzVehicleID ~= nil and getVehicleById then
        vehicle = getVehicleById(self.pzVehicleID)
        if vehicle then self.vehicle = vehicle end
    end
    s.loaded = vehicle ~= nil
    s.vehicle = vehicle
    s.vehicleID = (vehicle and ARIS.getVehicleID(vehicle)) or self.knownVehicleID
    if s.vehicleID then self.knownVehicleID = s.vehicleID end
    s.record = s.vehicleID and ARIS.dbByVehicleID and ARIS.dbByVehicleID[s.vehicleID] or nil
    s.currentLotID = s.record and s.record.LotID or nil
    s.currentClass = ARIS.getLotClassID(s.currentLotID)    -- nil when that room is gone from the maps
    s.ownClass = ARIS.vehiclesData and ARIS.vehiclesData[self.scriptName] or nil
    s.problem = ARIS.ISRVInteriorCustomLink.getProblem(self.script, s.ownClass)
    return s
end

function ARIS.ISRVInteriorCustomLink:isListedClass(lotClass)
    for _, c in ipairs(self.classes) do
        if c == lotClass then return true end
    end
    return false
end

-- The first room of a type that no vehicle has, or nil
function ARIS.ISRVInteriorCustomLink:firstFreeRoom(lotClass)
    for lotIndex = 1, ARIS.AdminUI.getRoomCount(lotClass) do
        local lotID = lotClass .. "_" .. lotIndex
        if not (ARIS.dbByLotID and ARIS.dbByLotID[lotID]) then return lotID end
    end
    return nil
end

-- One row per room type, plus "All types" on top
function ARIS.ISRVInteriorCustomLink:populateClasses()
    self.classList:clear()
    self.classList:addItem(getText("IGUI_ARIS_Admin_AllTypes"), { lotClass = ARIS.ISRVInteriorCustomLink.allClasses })
    for _, lotClass in ipairs(self.classes) do
        local item = self.classList:addItem(lotClass, { lotClass = lotClass })
        if not ARIS.lots[lotClass] then
            item.tooltip = getText("IGUI_ARIS_Admin_UndefinedType")
        elseif ARIS.AdminUI.getRoomCount(lotClass) == 0 then
            item.tooltip = getText("IGUI_ARIS_Admin_NoRooms")
        end
    end
    self:selectClassRow()
end

function ARIS.ISRVInteriorCustomLink:selectClassRow()
    for i, item in ipairs(self.classList.items) do
        if item.item.lotClass == self.selectedClass then
            self.classList.selected = i
            self.classList:ensureVisible(i)
            return
        end
    end
end

function ARIS.ISRVInteriorCustomLink:refreshData(force)
    local waiting = not ARIS.dbByLotID or not ARIS.dbByVehicleID
    if waiting and ARIS.ClientCheckDbExist then
        ARIS.ClientCheckDbExist()     -- asks the server for the data
    end
    local waitingChanged = waiting ~= self.waiting
    self.waiting = waiting

    if self.vehiclesVersion ~= ARIS.vehiclesDataVersion then
        self:onVehiclesChanged()
    end

    self.state = self:getVehicleState()
    self:checkPending()
    -- Same counts and change check as the Room Manager
    local changed = ARIS.ISRVInteriorAdmin.scanData(self)
    if force or changed or waitingChanged or self.state.currentLotID ~= self.shownCurrentLotID then
        self.shownCurrentLotID = self.state.currentLotID
        self:populateRooms(not force)
    end
    self:updateHeader()
    self:updateButtons()
end

-- Lists the rooms of the selected type that pass the filter and search. keepScroll
-- keeps the list where it is when the data changed under it.
function ARIS.ISRVInteriorCustomLink:populateRooms(keepScroll)
    local list = self.roomList
    local yScroll = list:getYScroll()
    list:clear()
    list.selected = 0
    list.smoothScrollTargetY = nil
    list.smoothScrollY = nil

    if not self.waiting then
        local classes = self.classes
        if self.selectedClass ~= ARIS.ISRVInteriorCustomLink.allClasses then classes = { self.selectedClass } end
        local filter = self.filterCombo:getOptionData(self.filterCombo.selected) or "all"
        local search = self.searchText or ""
        local now = getTimestamp()
        for _, lotClass in ipairs(classes) do
            for lotIndex = 1, ARIS.AdminUI.getRoomCount(lotClass) do
                local info = ARIS.ISRVInteriorAdmin.getRoomInfo(lotClass, lotIndex, now)
                if info and ARIS.ISRVInteriorCustomLink.roomMatches(info, filter, search) then
                    local item = list:addItem(info.lotID, { lotID = info.lotID, lotClass = lotClass, lotIndex = lotIndex })
                    if info.lotID == self.selectedLotID then
                        list.selected = item.itemindex
                    end
                end
            end
        end
    end

    list:setScrollHeight(#list.items * list.itemheight)
    if keepScroll then
        list:setYScroll(yScroll)
    else
        list:setYScroll(0)
        if list.selected > 0 then list:ensureVisible(list.selected) end
    end
end

-- Shows a room, or a whole type when lotID is nil; with neither, every room
function ARIS.ISRVInteriorCustomLink:selectRoom(lotID, lotClass)
    local roomClass = ARIS.getLotClassID(lotID)
    if roomClass then lotClass = roomClass end
    self.selectedLotID = roomClass and lotID or nil
    self.selectedClass = (lotClass and self:isListedClass(lotClass)) and lotClass or ARIS.ISRVInteriorCustomLink.allClasses
    self.filterCombo:selectData("all")
    self:selectClassRow()
    self:populateRooms(false)
    self:updateHeader()
    self:updateButtons()
end

-- Where the window opens: on the room the vehicle has, or else on the first free room of
-- its own type, so the usual case is one click on Link to Room
function ARIS.ISRVInteriorCustomLink:selectInitial()
    local s = self.state
    if s.currentClass then
        self:selectRoom(s.currentLotID)
    elseif s.ownClass and self:isListedClass(s.ownClass) then
        self:selectRoom(self:firstFreeRoom(s.ownClass), s.ownClass)
    else
        self:selectRoom(nil, nil)
    end
end

function ARIS.ISRVInteriorCustomLink:getSelectedInfo()
    local lotClass, lotIndex = ARIS.getLotClassID(self.selectedLotID)
    if not lotClass then return nil end
    return ARIS.ISRVInteriorAdmin.getRoomInfo(lotClass, lotIndex)
end

-- What linking this vehicle to a room does, as lines with colours, most important first
function ARIS.ISRVInteriorCustomLink:getOutcome(info)
    local s = self.state
    local colors = ARIS.AdminUI.colors
    local lines = {}
    if info.lotID == s.currentLotID then
        table.insert(lines, { text = getText("IGUI_ARIS_CustomLink_OutcomeCurrent"), color = colors.accent })
        return lines
    end
    if info.link then
        table.insert(lines, { text = getText("IGUI_ARIS_CustomLink_OutcomeTake", ARIS.ISRVInteriorAdmin.formatID(info.vehicleID)), color = colors.used })
    else
        table.insert(lines, { text = getText("IGUI_ARIS_CustomLink_OutcomeFree"), color = colors.free })
    end
    if s.currentLotID and s.currentClass then
        table.insert(lines, { text = getText("IGUI_ARIS_CustomLink_OutcomeLeave", s.currentLotID), color = colors.used })
    elseif s.currentLotID then
        table.insert(lines, { text = getText("IGUI_ARIS_CustomLink_OutcomeLeaveMissing", s.currentLotID), color = colors.dim })
    end
    if s.ownClass and info.lotClass ~= s.ownClass then
        table.insert(lines, { text = getText("IGUI_ARIS_CustomLink_OutcomeOtherType", s.ownClass), color = colors.dim })
    end
    return lines
end

-- Waits for the server's update to show the link or unlink, or gives up after a while
function ARIS.ISRVInteriorCustomLink:checkPending()
    local p = self.pending
    if not p then return end
    local s = self.state
    local colors = ARIS.AdminUI.colors
    local done = false
    if p.kind == "link" then
        local link = ARIS.dbByLotID and ARIS.dbByLotID[p.lotID]
        if link and link.VehicleID ~= nil then
            if s.vehicleID ~= nil then
                done = link.VehicleID == s.vehicleID
            else
                -- No ID on this client yet: the room changing hands is the server's answer
                done = link.VehicleID ~= p.before
            end
            if done then self.knownVehicleID = link.VehicleID end
        end
        if done then
            self.notice = { text = getText("IGUI_ARIS_CustomLink_Linked", p.lotID), color = colors.free }
            self.selectedLotID = p.lotID
        end
    else
        local record = ARIS.dbByVehicleID and ARIS.dbByVehicleID[p.vehicleID]
        done = not record or record.LotID ~= p.lotID
        if done then
            self.notice = { text = getText("IGUI_ARIS_CustomLink_Unlinked", p.lotID), color = colors.free }
        end
    end
    if done then
        self.pending = nil
        self.state = self:getVehicleState()
    elseif getTimestampMs() - p.since > ARIS.ISRVInteriorCustomLink.pendingTimeoutMs then
        self.pending = nil
        self.notice = { text = getText("IGUI_ARIS_CustomLink_NotConfirmed"), color = colors.bad }
    end
end

function ARIS.ISRVInteriorCustomLink:updateHeader()
    local L = self.layout
    local colors = ARIS.AdminUI.colors
    local s = self.state
    local info, note, noteColor, tooltip
    if self.selectedClass == ARIS.ISRVInteriorCustomLink.allClasses then
        local total, used = 0, 0
        for _, lotClass in ipairs(self.classes) do
            total = total + ARIS.AdminUI.getRoomCount(lotClass)
            used = used + (self.usedCounts[lotClass] or 0)
        end
        info = getText("IGUI_ARIS_Admin_StatFree") .. ": " .. (self.waiting and "-" or math.max(0, total - used)) .. " / " .. total
        note, noteColor = getText("IGUI_ARIS_CustomLink_AllTypesLine"), colors.dim
    else
        local lotClass = self.selectedClass
        local total = ARIS.AdminUI.getRoomCount(lotClass)
        if not ARIS.lots[lotClass] then
            info = getText("IGUI_ARIS_Admin_UndefinedType")
        elseif total == 0 then
            info = getText("IGUI_ARIS_Admin_NoRooms")
        else
            local free = math.max(0, total - (self.usedCounts[lotClass] or 0))
            info = getText("IGUI_ARIS_Admin_Size") .. ": " .. ARIS.AdminUI.getSizeText(lotClass)
                .. "     " .. getText("IGUI_ARIS_Admin_StatFree") .. ": " .. (self.waiting and "-" or free) .. " / " .. total
        end
        if lotClass == s.ownClass then
            note, noteColor = getText("IGUI_ARIS_CustomLink_OwnTypeLine"), total > 0 and colors.free or colors.dim
        elseif s.ownClass then
            note, noteColor = getText("IGUI_ARIS_CustomLink_OtherTypeLine", s.ownClass), colors.used
            tooltip = ARIS.AdminUI.getEntryTooltip(s.ownClass)
        end
    end
    self.lblInfo:setName(ARIS.ClientUI.fitText(UIFont.Small, info, L.rightW))
    local fitted = note and ARIS.ClientUI.fitText(UIFont.Small, note, L.rightW) or ""
    self.lblNote:setName(fitted)
    if noteColor then self.lblNote:setColor(noteColor.r, noteColor.g, noteColor.b) end
    -- The whole note when it had to be cut, and how players get in
    local tip = nil
    if note and fitted ~= note then tip = note end
    if tooltip then tip = tip and (tip .. "\n\n" .. tooltip) or tooltip end
    self.lblNote:setTooltip(tip)
end

function ARIS.ISRVInteriorCustomLink:updateButtons()
    local s = self.state
    local info = self:getSelectedInfo()
    local busy = self.pending ~= nil
    local ready = s.loaded and not self.waiting and not busy

    local linkTip = nil
    if not s.loaded then
        linkTip = getText("IGUI_ARIS_CustomLink_NotLoaded")
    elseif info and info.lotID == s.currentLotID then
        linkTip = getText("IGUI_ARIS_CustomLink_OutcomeCurrent")
    end
    self.btnLink:setEnable(ready and info ~= nil and info.lotID ~= s.currentLotID)
    self.btnLink:setTooltip(linkTip)
    self.btnUnlink:setEnable(ready and s.currentLotID ~= nil)
    self.btnUnlink:setTooltip(not s.loaded and getText("IGUI_ARIS_CustomLink_NotLoaded") or getText("IGUI_ARIS_CustomLink_UnlinkTooltip"))

    local canTeleport = ARIS.AdminUI.canTeleport(getSpecificPlayer(self.playerNum))
    self.btnTeleport:setEnable(info ~= nil and canTeleport)
    self.btnTeleport:setTooltip(not canTeleport and getText("IGUI_ARIS_Admin_NoTeleportPermission") or nil)
end

-- The Vehicle Manager changed room types: this model's own type and the types listed
function ARIS.ISRVInteriorCustomLink:onVehiclesChanged()
    self.vehiclesVersion = ARIS.vehiclesDataVersion
    self.classes = ARIS.AdminUI.getSortedClasses()
    if self.selectedClass ~= ARIS.ISRVInteriorCustomLink.allClasses and not self:isListedClass(self.selectedClass) then
        self.selectedClass = ARIS.ISRVInteriorCustomLink.allClasses
    end
    self:populateClasses()
    self:populateRooms(false)
end

---------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------

-- doDrawItem of the room types list; self is the list
function ARIS.ISRVInteriorCustomLink.drawClassRow(list, y, item, alt)
    local h = list.itemheight
    if y + list:getYScroll() + h < 0 or y + list:getYScroll() >= list.height then
        return y + h
    end
    local window = list.adminWindow
    local colors = ARIS.AdminUI.colors
    local lotClass = item.item.lotClass
    local isAll = lotClass == ARIS.ISRVInteriorCustomLink.allClasses
    ARIS.AdminUI.drawRowBackground(list, y, item)

    local total, used, sizeText = 0, 0, ""
    if isAll then
        for _, c in ipairs(window.classes) do
            total = total + ARIS.AdminUI.getRoomCount(c)
            used = used + (window.usedCounts[c] or 0)
        end
    else
        total = ARIS.AdminUI.getRoomCount(lotClass)
        used = window.usedCounts[lotClass] or 0
        sizeText = ARIS.AdminUI.getSizeText(lotClass)
    end
    local free = math.max(0, total - used)

    local nameColor = colors.text
    if isAll then
        nameColor = colors.accent
    elseif total == 0 then
        nameColor = colors.bad
    end
    ARIS.AdminUI.drawCell(list, 1, y, item.text, nameColor)
    -- Tags after the name: the vehicle's own type, and the type of the room it has
    local tagX = list.columns[1].size + ARIS.AdminUI.textPad + ARIS.ClientUI.measure(list.font, item.text) + window.layout.pad
    local textY = y + (h - list.fontHgt) / 2
    if not isAll and lotClass == window.state.ownClass then
        local tag = getText("IGUI_ARIS_CustomLink_TagOwn")
        list:drawText(tag, tagX, textY, colors.free.r, colors.free.g, colors.free.b, 1, list.font)
        tagX = tagX + ARIS.ClientUI.measure(list.font, tag) + window.layout.pad
    end
    if not isAll and lotClass == window.state.currentClass then
        list:drawText(getText("IGUI_ARIS_CustomLink_TagLinked"), tagX, textY, colors.accent.r, colors.accent.g, colors.accent.b, 1, list.font)
    end
    ARIS.AdminUI.drawCell(list, 2, y, sizeText, colors.dim)
    if window.waiting then
        ARIS.AdminUI.drawCell(list, 3, y, "-", colors.dim)
    else
        ARIS.AdminUI.drawCell(list, 3, y, tostring(free), free > 0 and colors.free or colors.bad)
    end
    ARIS.AdminUI.drawCell(list, 4, y, tostring(total), colors.text)

    -- Occupancy bar along the bottom of the row
    if total > 0 and not window.waiting then
        local barW = list:getWidth() - 2
        local filled = math.floor(barW * math.min(1, used / total))
        list:drawRect(1, y + h - 3, barW, 2, 0.25, colors.dim.r, colors.dim.g, colors.dim.b)
        if filled > 0 then
            list:drawRect(1, y + h - 3, filled, 2, 0.85, colors.used.r, colors.used.g, colors.used.b)
        end
    end
    return y + h
end

-- doDrawItem of the rooms list; values are read live so dates and links stay current
function ARIS.ISRVInteriorCustomLink.drawRoomRow(list, y, item, alt)
    local h = list.itemheight
    if y + list:getYScroll() + h < 0 or y + list:getYScroll() >= list.height then
        return y + h
    end
    local window = list.adminWindow
    local colors = ARIS.AdminUI.colors
    local data = item.item
    local now = getTimestamp()
    local info = ARIS.ISRVInteriorAdmin.getRoomInfo(data.lotClass, data.lotIndex, now)
    if not info then return y + h end
    ARIS.AdminUI.drawRowBackground(list, y, item)

    local isCurrent = info.lotID == window.state.currentLotID
    local status = isCurrent and ARIS.ISRVInteriorCustomLink.currentStatus or ARIS.ISRVInteriorAdmin.statuses[info.status]
    ARIS.AdminUI.drawCell(list, "room", y, info.lotID, isCurrent and colors.accent or colors.text)
    ARIS.AdminUI.drawCell(list, "status", y, getText(status.key), status.color)
    if info.link then
        ARIS.AdminUI.drawCell(list, "vehicle", y, ARIS.ISRVInteriorAdmin.formatID(info.vehicleID), colors.text)
        ARIS.AdminUI.drawCell(list, "visited", y, info.link.LastVisitedDateTime and ARIS.ISRVInteriorAdmin.formatDate(info.link.LastVisitedDateTime) or getText("IGUI_ARIS_Admin_Never"), colors.dim)
        if info.expiry then
            if info.expiry < now then
                ARIS.AdminUI.drawCell(list, "expires", y, getText("IGUI_ARIS_Admin_StatusExpired"), colors.bad)
            else
                ARIS.AdminUI.drawCell(list, "expires", y, getText("IGUI_ARIS_Admin_TimeIn", ARIS.ISRVInteriorAdmin.formatSpan(info.expiry - now)), colors.text)
            end
        else
            ARIS.AdminUI.drawCell(list, "expires", y, getText("IGUI_ARIS_Admin_Never"), colors.dim)
        end
    else
        for _, id in ipairs({ "vehicle", "visited", "expires" }) do
            ARIS.AdminUI.drawCell(list, id, y, "-", colors.dim)
        end
    end
    return y + h
end

-- The vehicle card: name and script, then ID, room type, way in and linked room, then
-- one line on whether players can get in
function ARIS.ISRVInteriorCustomLink:drawCard(panel)
    local L = self.layout
    local colors = ARIS.AdminUI.colors
    local s = self.state
    local measure = ARIS.ClientUI.measure

    -- Name, then the script name in what is left before the buttons
    local room = self.btnRooms.x - L.pad * 2
    local name = ARIS.ClientUI.fitText(UIFont.Medium, self.displayName, math.floor(room * 0.6))
    panel:drawText(name, L.pad, L.pad + (L.titleRowH - L.fontM) / 2, colors.text.r, colors.text.g, colors.text.b, 1, UIFont.Medium)
    local scriptX = L.pad + measure(UIFont.Medium, name) + L.pad
    local scriptText = ARIS.ClientUI.fitText(UIFont.Small, self.scriptName, room - scriptX + L.pad)
    panel:drawText(scriptText, scriptX, L.pad + (L.titleRowH - L.fontS) / 2, colors.dim.r, colors.dim.g, colors.dim.b, 1, UIFont.Small)

    local idText, idColor = getText("IGUI_ARIS_CustomLink_NoIDYet"), colors.dim
    if s.vehicleID then idText, idColor = ARIS.ISRVInteriorAdmin.formatID(s.vehicleID), colors.text end
    local typeText, typeColor = getText("IGUI_ARIS_CustomLink_None"), colors.bad
    if s.ownClass then typeText, typeColor = s.ownClass, (s.problem and colors.bad or colors.text) end
    local entryText = s.ownClass and ARIS.AdminUI.getEntryText(s.ownClass) or "-"
    local linkedText, linkedColor = getText("IGUI_ARIS_CustomLink_None"), colors.dim
    if self.waiting then
        linkedText = "-"
    elseif s.currentLotID then
        if s.currentClass then
            linkedText, linkedColor = s.currentLotID, colors.accent
        else
            linkedText, linkedColor = getText("IGUI_ARIS_CustomLink_MissingRoom", s.currentLotID), colors.bad
        end
    end
    local cells = {
        { "IGUI_ARIS_Admin_VehicleID", idText, idColor },
        { "IGUI_ARIS_CustomLink_RoomType", typeText, typeColor },
        { "IGUI_ARIS_Admin_Entry", entryText or "-", (s.problem and s.problem ~= "noType") and colors.bad or colors.text },
        { "IGUI_ARIS_CustomLink_LinkedRoom", linkedText, linkedColor },
    }
    local cellW = math.floor((self.btnUnlink.x - L.pad * 2) / #cells)
    for i, cell in ipairs(cells) do
        local cx = L.pad + (i - 1) * cellW
        panel:drawText(getText(cell[1]), cx, self.gridY, colors.dim.r, colors.dim.g, colors.dim.b, 1, UIFont.Small)
        panel:drawText(ARIS.ClientUI.fitText(UIFont.Small, cell[2], cellW - L.pad), cx, self.gridY + L.fontS, cell[3].r, cell[3].g, cell[3].b, 1, UIFont.Small)
    end

    -- Whether players can get in
    local note, noteColor
    if not s.loaded then
        note, noteColor = getText("IGUI_ARIS_CustomLink_NotLoaded"), colors.bad
    elseif self.waiting then
        note, noteColor = getText("IGUI_ARIS_Admin_Waiting"), colors.bad
    elseif s.problem then
        note, noteColor = ARIS.ISRVInteriorCustomLink.getProblemText(s.problem, s.ownClass), colors.bad
    elseif s.currentLotID and not s.currentClass then
        -- Entering would look for a room that isn't there
        note, noteColor = getText("IGUI_ARIS_CustomLink_ProblemMissingRoom", s.currentLotID), colors.bad
    else
        note, noteColor = getText("IGUI_ARIS_CustomLink_NoteOK"), colors.dim
    end
    local noteY = self.gridY + L.gridRowH + math.floor(L.pad / 2)
    panel:drawText(ARIS.ClientUI.fitText(UIFont.Small, note, panel.width - L.pad * 2), L.pad, noteY, noteColor.r, noteColor.g, noteColor.b, 1, UIFont.Small)
end

-- Titles above the lists, and the labels in front of the filter controls
function ARIS.ISRVInteriorCustomLink:prerender()
    ISCollapsableWindow.prerender(self)
    local L = self.layout
    local colors = ARIS.AdminUI.colors
    self:drawText(getText("IGUI_ARIS_Admin_RoomTypes"), self.leftX, self.leftTitleY, colors.text.r, colors.text.g, colors.text.b, 1, UIFont.Medium)
    local title = self.selectedClass == ARIS.ISRVInteriorCustomLink.allClasses and getText("IGUI_ARIS_Admin_AllTypes") or self.selectedClass
    self:drawText(title, self.rightX, self.headerY, colors.accent.r, colors.accent.g, colors.accent.b, 1, UIFont.Medium)
    local labelY = self.filterY + (L.ctrlH - L.fontS) / 2
    self:drawText(getText("IGUI_ARIS_Admin_Show"), self.filterLabelX, labelY, colors.dim.r, colors.dim.g, colors.dim.b, 1, UIFont.Small)
    self:drawText(getText("IGUI_ARIS_Admin_Search"), self.searchLabelX, labelY, colors.dim.r, colors.dim.g, colors.dim.b, 1, UIFont.Small)
end

function ARIS.ISRVInteriorCustomLink:render()
    ISCollapsableWindow.render(self)
    if #self.roomList.items == 0 then
        local text = self.waiting and getText("IGUI_ARIS_Admin_Waiting") or getText("IGUI_ARIS_Admin_NoMatch")
        local dim = ARIS.AdminUI.colors.dim
        self:drawTextCentre(text, self.roomList.x + self.roomList.width / 2, self.roomList.y + self.layout.rowH, dim.r, dim.g, dim.b, 1, UIFont.Small)
    end
end

-- The selected room: its status, who has it, what linking does; the result of the last
-- link or unlink next to the buttons
function ARIS.ISRVInteriorCustomLink:drawDetails(panel)
    local L = self.layout
    local colors = ARIS.AdminUI.colors
    local now = getTimestamp()
    local info = self:getSelectedInfo()
    local actionY = L.detailsH - L.pad - L.ctrlH

    local notice = self.notice
    if self.pending then
        local key = self.pending.kind == "link" and "IGUI_ARIS_CustomLink_Linking" or "IGUI_ARIS_CustomLink_Unlinking"
        notice = { text = getText(key), color = colors.used }
    end
    -- The notice goes beside the buttons, or when too long there, on the last text lines
    -- above them, which the outcome then leaves free
    local noticeLines = nil
    if notice then
        local besideW = panel.width - self.noticeX - L.pad
        if ARIS.ClientUI.measure(UIFont.Small, notice.text) <= besideW then
            panel:drawText(notice.text, self.noticeX, actionY + (L.ctrlH - L.fontS) / 2, notice.color.r, notice.color.g, notice.color.b, 1, UIFont.Small)
        else
            noticeLines = ARIS.ClientUI.wrapText(UIFont.Small, notice.text, panel.width - L.pad * 2, 2)
            local y = actionY - L.pad - #noticeLines * L.fontS
            for _, line in ipairs(noticeLines) do
                panel:drawText(line, L.pad, y, notice.color.r, notice.color.g, notice.color.b, 1, UIFont.Small)
                y = y + L.fontS
            end
        end
    end

    if not info then
        panel:drawTextCentre(getText("IGUI_ARIS_Admin_SelectRoom"), panel.width / 2, (actionY - L.fontS) / 2, colors.dim.r, colors.dim.g, colors.dim.b, 1, UIFont.Small)
        return
    end

    local isCurrent = info.lotID == self.state.currentLotID
    local status = isCurrent and ARIS.ISRVInteriorCustomLink.currentStatus or ARIS.ISRVInteriorAdmin.statuses[info.status]
    local title = getText("IGUI_ARIS_Admin_RoomTitle", info.lotID)
    panel:drawText(title, L.pad, L.pad, colors.text.r, colors.text.g, colors.text.b, 1, UIFont.Medium)
    local statusX = L.pad + ARIS.ClientUI.measure(UIFont.Medium, title) + L.pad * 2
    panel:drawText(getText(status.key), statusX, L.pad + (L.fontM - L.fontS) / 2, status.color.r, status.color.g, status.color.b, 1, UIFont.Small)

    local vehicleText, visited, expires = "-", "-", "-"
    local expiresColor = colors.text
    if info.link then
        vehicleText = ARIS.ISRVInteriorAdmin.formatID(info.vehicleID)
        visited = info.link.LastVisitedDateTime and ARIS.ISRVInteriorAdmin.formatDateRelative(info.link.LastVisitedDateTime, now) or getText("IGUI_ARIS_Admin_Never")
        expires = getText("IGUI_ARIS_Admin_Never")
        if info.expiry then
            expires = ARIS.ISRVInteriorAdmin.formatDateRelative(info.expiry, now)
            if info.expiry < now then expiresColor = colors.bad end
        end
    end
    local cells = {
        { "IGUI_ARIS_Admin_VehicleID", vehicleText, colors.text },
        { "IGUI_ARIS_Admin_LastVisited", visited, colors.text },
        { "IGUI_ARIS_Admin_Expires", expires, expiresColor },
    }
    local gridY = L.pad + L.fontM + L.pad
    local lineY = gridY
    if L.detailsGrid then
        local cellW = math.floor((panel.width - L.pad * 2) / 3)
        for i, cell in ipairs(cells) do
            local cx = L.pad + (i - 1) * cellW
            panel:drawText(getText(cell[1]), cx, gridY, colors.dim.r, colors.dim.g, colors.dim.b, 1, UIFont.Small)
            panel:drawText(ARIS.ClientUI.fitText(UIFont.Small, cell[2], cellW - L.pad), cx, gridY + L.fontS, cell[3].r, cell[3].g, cell[3].b, 1, UIFont.Small)
        end
        lineY = gridY + L.gridRowH + math.floor(L.pad / 2)
    end

    -- What linking does, wrapped into the lines the card keeps for it
    local left = L.outcomeLines - (noticeLines and #noticeLines or 0)
    for _, outcome in ipairs(self:getOutcome(info)) do
        if left <= 0 then break end
        for _, line in ipairs(ARIS.ClientUI.wrapText(UIFont.Small, outcome.text, panel.width - L.pad * 2, left)) do
            panel:drawText(line, L.pad, lineY, outcome.color.r, outcome.color.g, outcome.color.b, 1, UIFont.Small)
            lineY = lineY + L.fontS
            left = left - 1
        end
    end
end

---------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------

function ARIS.ISRVInteriorCustomLink:update()
    ISCollapsableWindow.update(self)
    local now = getTimestampMs()
    if now - self.lastScanMs >= ARIS.ISRVInteriorCustomLink.scanIntervalMs then
        self.lastScanMs = now
        self:refreshData(false)
    end
end

-- Called by ARIS.onLotLinkChanged when a room is linked or released
function ARIS.ISRVInteriorCustomLink:data_onChange(lotID, isTaken)
    self:refreshData(false)
end

function ARIS.ISRVInteriorCustomLink:onClassSelected(data)
    if not data or data.lotClass == self.selectedClass then return end
    self.selectedClass = data.lotClass
    -- Keep the selected room only if the new list can show it
    if data.lotClass ~= ARIS.ISRVInteriorCustomLink.allClasses and ARIS.getLotClassID(self.selectedLotID) ~= data.lotClass then
        self.selectedLotID = nil
        self.notice = nil
    end
    self:populateRooms(false)
    self:updateHeader()
    self:updateButtons()
end

function ARIS.ISRVInteriorCustomLink:onRoomSelected(data)
    if not data then return end
    if data.lotID ~= self.selectedLotID then self.notice = nil end
    self.selectedLotID = data.lotID
    self:updateButtons()
end

function ARIS.ISRVInteriorCustomLink:onFilterChange()
    self:populateRooms(false)
end

-- onTextChangeFunction of the search box; self is the window
function ARIS.ISRVInteriorCustomLink:onSearchChange()
    local text = ARIS.ISRVInteriorCustomLink.cleanSearch(self.searchBox:getInternalText())
    if text ~= self.searchText then
        self.searchText = text
        self:populateRooms(false)
    end
end

function ARIS.ISRVInteriorCustomLink:onRefresh()
    if ARIS.ClientForceSync then
        ARIS.ClientForceSync()
    end
    self:refreshData(true)
end

function ARIS.ISRVInteriorCustomLink:onOpenRoomManager()
    local lotClass = self.selectedClass ~= ARIS.ISRVInteriorCustomLink.allClasses and self.selectedClass or nil
    ARIS.openRVInteriorAdmin(self.playerNum, self.selectedLotID or self.state.currentLotID, lotClass)
end

function ARIS.ISRVInteriorCustomLink:onOpenVehicleManager()
    ARIS.openRVVehicleAdmin(self.playerNum, self.scriptName)
end

-- Onto the square the Enter RV action uses, to look at the room first
function ARIS.ISRVInteriorCustomLink:onTeleportRoom()
    local info = self:getSelectedInfo()
    if not info then return end
    local offset = info.lot.teleportOffset or { x = 0, y = 0 }
    ARIS.ISRVInteriorAdmin.teleportTo(self, info.room.sx + offset.x, info.room.sy + offset.y, info.room.sz or 0)
end

-- Asks first, saying what the link does
function ARIS.ISRVInteriorCustomLink:onLink()
    local info = self:getSelectedInfo()
    self.state = self:getVehicleState()
    if not info or not self.state.loaded or info.lotID == self.state.currentLotID then return end
    local width = ARIS.ClientUI.scale(ARIS.ISRVInteriorCustomLink.confirmWidth)
    local lines = { getText("IGUI_ARIS_CustomLink_Confirm", self.displayName, info.lotID), "" }
    for _, outcome in ipairs(self:getOutcome(info)) do
        for _, line in ipairs(ARIS.ClientUI.wrapText(UIFont.Small, outcome.text, width, 4)) do
            table.insert(lines, line)
        end
    end
    local lotID = info.lotID
    ARIS.AdminUI.confirm(self.playerNum, table.concat(lines, "\n"), self, function(window) window:doLink(lotID) end)
end

function ARIS.ISRVInteriorCustomLink:doLink(lotID)
    self.state = self:getVehicleState()
    local s = self.state
    if not s.loaded or not ARIS.getLotClassID(lotID) then return end
    local link = ARIS.dbByLotID and ARIS.dbByLotID[lotID]
    self.pending = { kind = "link", lotID = lotID, since = getTimestampMs(), before = link and link.VehicleID or false }
    self.notice = nil
    local playerObj = getSpecificPlayer(self.playerNum)
    if isClient() then
        sendClientCommand(playerObj, "ARIS", "linkVehicleLot", { pzVehicleID = s.vehicle:getId(), lotID = lotID })
    else
        ARIS.linkVehicleLot(playerObj, { vehicle = s.vehicle, lotID = lotID })
    end
    self:refreshData(false)
end

function ARIS.ISRVInteriorCustomLink:onUnlink()
    self.state = self:getVehicleState()
    local s = self.state
    if not s.loaded or not s.currentLotID then return end
    local message = getText("IGUI_ARIS_CustomLink_ConfirmUnlink", self.displayName, s.currentLotID)
        .. "\n\n" .. getText("IGUI_ARIS_CustomLink_UnlinkNote")
    ARIS.AdminUI.confirm(self.playerNum, message, self, function(window) window:doUnlink() end)
end

function ARIS.ISRVInteriorCustomLink:doUnlink()
    self.state = self:getVehicleState()
    local s = self.state
    if not s.loaded or not s.currentLotID then return end
    self.pending = { kind = "unlink", lotID = s.currentLotID, vehicleID = s.vehicleID, since = getTimestampMs() }
    self.notice = nil
    local playerObj = getSpecificPlayer(self.playerNum)
    if isClient() then
        sendClientCommand(playerObj, "ARIS", "unlinkVehicle", { pzVehicleID = s.vehicle:getId() })
    else
        ARIS.unlinkVehicle(playerObj, { vehicle = s.vehicle })
    end
    self:refreshData(false)
end

function ARIS.ISRVInteriorCustomLink:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if ARIS.customLink_instance == self then
        ARIS.customLink_instance = nil
    end
end

function ARIS.ISRVInteriorCustomLink:new(x, y, playerNum, vehicle, classes, layout)
    local o = ISCollapsableWindow:new(x, y, layout.width, layout.height)
    setmetatable(o, self)
    self.__index = self
    o.playerNum = playerNum
    o.vehicle = vehicle
    o.pzVehicleID = vehicle:getId()
    o.script = vehicle:getScript()
    o.scriptName = tostring(o.script:getFullName())
    o.displayName = ARIS.ISRVVehicleAdmin.displayNameOf(o.script)
    o.classes = classes
    o.layout = layout
    o.vehiclesVersion = ARIS.vehiclesDataVersion
    o.selectedClass = ARIS.ISRVInteriorCustomLink.allClasses
    o.selectedLotID = nil
    o.searchText = ""
    o.usedCounts = {}
    o.missingCount = 0
    o.snapshot = {}
    o.waiting = false
    o.lastScanMs = 0
    o.title = getText("IGUI_ARIS_ISRVInteriorCustomLink_Title")
    o.backgroundColor = {r = 0.08, g = 0.08, b = 0.11, a = 0.96}
    o.borderColor = {r = 0.4, g = 0.4, b = 0.4, a = 1}
    o.moveWithMouse = true
    o.pin = true
    o:setResizable(false)
    o:setDrawFrame(true)
    return o
end

-- Opens the window on a vehicle, replacing one already open
function ARIS.openISRVInteriorCustomLink(playerNum, vehicle)
    local playerObj = getSpecificPlayer(playerNum)
    if not vehicle or not ARIS.AdminUI.canOpen(playerObj) then return end
    if ARIS.customLink_instance then
        ARIS.customLink_instance:close()
    end
    local classes = ARIS.AdminUI.getSortedClasses()
    local layout = ARIS.ISRVInteriorCustomLink.computeLayout(classes)
    local x, y = ARIS.ClientUI.centerOnScreen(layout.width, layout.height)
    local ui = ARIS.ISRVInteriorCustomLink:new(x, y, playerNum, vehicle, classes, layout)
    ui:initialise()
    ui:addToUIManager()
    ui:selectInitial()
    ARIS.customLink_instance = ui
    return ui
end
