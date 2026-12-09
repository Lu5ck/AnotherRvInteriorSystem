-- Admin overview of every RV interior room.
--
-- The left list shows each room type (lot class) with its room size and how many of its
-- rooms are occupied and free. Selecting a type lists all of its rooms on the right with
-- the linked vehicle, link dates and expiry; the selected room's details sit underneath
-- with admin actions: teleport to the room or to its vehicle, and unlink the room.
--
-- Everything is read from the client's copy of the database (ARIS.dbByLotID and
-- ARIS.dbByVehicleID) and the room layout (ARIS.lots). While open, the window checks the
-- database once a second and updates when rooms are linked or released, so the sync code
-- needs no changes to keep it current.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISComboBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISLabel"
require "ARIS_Client_UI_Utilities"
require "ISUI/ARIS_ISAdminCommon"

ARIS.ISRVInteriorAdmin = ISCollapsableWindow:derive("ARIS.ISRVInteriorAdmin")

ARIS.ISRVInteriorAdmin.allClasses = "*"      -- class data of the "All types" row
ARIS.ISRVInteriorAdmin.scanIntervalMs = 1000   -- how often the window checks the room data

ARIS.ISRVInteriorAdmin.statuses = {
    free = { key = "IGUI_ARIS_Admin_StatusFree", color = ARIS.AdminUI.colors.free },
    used = { key = "IGUI_ARIS_Admin_StatusOccupied", color = ARIS.AdminUI.colors.used },
    expired = { key = "IGUI_ARIS_Admin_StatusExpired", color = ARIS.AdminUI.colors.bad },
    broken = { key = "IGUI_ARIS_Admin_StatusBroken", color = ARIS.AdminUI.colors.bad },
}

ARIS.ISRVInteriorAdmin.filters = {
    { data = "all", key = "IGUI_ARIS_Admin_FilterAll" },
    { data = "used", key = "IGUI_ARIS_Admin_FilterUsed" },
    { data = "free", key = "IGUI_ARIS_Admin_FilterFree" },
    { data = "expired", key = "IGUI_ARIS_Admin_FilterExpired" },
}

---------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------



-- Vehicle IDs are large whole numbers; print them without an exponent
function ARIS.ISRVInteriorAdmin.formatID(value)
    if value == nil then return "-" end
    if type(value) == "number" and value == math.floor(value) then
        local ok, text = pcall(string.format, "%d", value)
        if ok then return text end
    end
    return tostring(value)
end

function ARIS.ISRVInteriorAdmin.formatDate(timestamp)
    if type(timestamp) ~= "number" then return "-" end
    return os.date("%d-%b-%y %H:%M", timestamp)
end

-- 3d 4h / 5h 12m / 8m
function ARIS.ISRVInteriorAdmin.formatSpan(seconds)
    seconds = math.floor(math.abs(seconds))
    local days = math.floor(seconds / 86400)
    local hours = math.floor((seconds % 86400) / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    if days > 0 then return days .. "d " .. hours .. "h" end
    if hours > 0 then return hours .. "h " .. minutes .. "m" end
    return minutes .. "m"
end

-- "in 3d 4h" for the future, "3d 4h ago" for the past
function ARIS.ISRVInteriorAdmin.formatRelative(timestamp, now)
    if timestamp >= now then
        return getText("IGUI_ARIS_Admin_TimeIn", ARIS.ISRVInteriorAdmin.formatSpan(timestamp - now))
    end
    return getText("IGUI_ARIS_Admin_TimeAgo", ARIS.ISRVInteriorAdmin.formatSpan(now - timestamp))
end

function ARIS.ISRVInteriorAdmin.formatDateRelative(timestamp, now)
    if type(timestamp) ~= "number" then return "-" end
    return ARIS.ISRVInteriorAdmin.formatDate(timestamp) .. " (" .. ARIS.ISRVInteriorAdmin.formatRelative(timestamp, now) .. ")"
end

function ARIS.ISRVInteriorAdmin.formatCoord(x, y, z)
    if type(x) ~= "number" or type(y) ~= "number" then return "-" end
    return math.floor(x) .. "," .. math.floor(y) .. "," .. math.floor(z or 0)
end






-- When the server will release the room, worked out the same way as
-- ARIS.getExpiryDateTime on the server (which clients don't load): RvExpiry hours after
-- the last visit (or the link), or later if the vehicle's AVCS claim lasts longer.
-- nil when the room never expires: the expiry check only runs on a server, so rooms
-- in single player keep their vehicle.
function ARIS.ISRVInteriorAdmin.getExpiryDateTime(lotID)
    if ARIS.AdminUI.isSinglePlayer() then return nil end
    local link = ARIS.dbByLotID and ARIS.dbByLotID[lotID]
    if not link then return nil end
    local base = link.LastVisitedDateTime or link.AssignedDateTime
    local hours = SandboxVars.ARIS and SandboxVars.ARIS.RvExpiry
    if not base or not hours then return nil end
    local expiry = base + hours * 60 * 60

    if link.VehicleID and AVCS and AVCS.dbByVehicleSQLID and AVCS.dbByPlayerID
            and SandboxVars.AVCS and SandboxVars.AVCS.ClaimTimeout then
        local claim = AVCS.dbByVehicleSQLID[link.VehicleID]
        local owner = claim and claim.OwnerPlayerID and AVCS.dbByPlayerID[claim.OwnerPlayerID]
        if owner and owner.LastKnownLogonTime then
            local claimExpiry = owner.LastKnownLogonTime + SandboxVars.AVCS.ClaimTimeout * 60 * 60
            if claimExpiry > expiry then expiry = claimExpiry end
        end
    end
    return expiry
end

-- Everything shown for one room, read live from the client database.
-- status is "free", "used", "expired" (past its expiry; the server releases it within ten
-- minutes) or "broken" (the room points at a vehicle whose record is missing or points
-- at another room).
function ARIS.ISRVInteriorAdmin.getRoomInfo(lotClass, lotIndex, now)
    local lot = ARIS.lots[lotClass]
    local room = lot and lot.rooms and lot.rooms[lotIndex]
    if not room then return nil end

    local lotID = lotClass .. "_" .. lotIndex
    local info = { lotID = lotID, lotClass = lotClass, lotIndex = lotIndex, lot = lot, room = room, status = "free" }
    local link = ARIS.dbByLotID and ARIS.dbByLotID[lotID]
    if link then
        info.link = link
        info.vehicleID = link.VehicleID
        info.vehicle = link.VehicleID and ARIS.dbByVehicleID and ARIS.dbByVehicleID[link.VehicleID] or nil
        info.expiry = ARIS.ISRVInteriorAdmin.getExpiryDateTime(lotID)
        if not info.vehicle or info.vehicle.LotID ~= lotID then
            info.status = "broken"
        elseif info.expiry and info.expiry < (now or getTimestamp()) then
            info.status = "expired"
        else
            info.status = "used"
        end
    end
    return info
end



-- Sizes of everything in the window, measured from the current fonts so columns fit
-- at any font size setting
function ARIS.ISRVInteriorAdmin.computeLayout(classes)
    local L = ARIS.ClientUI.getMetrics()      -- font heights, padding, row and control heights
    local small = UIFont.Small

    local column = ARIS.AdminUI.column

    -- Room types list
    local widestClass = ARIS.ClientUI.measure(small, getText("IGUI_ARIS_Admin_AllTypes"))
    local widestRoom = 0
    for _, lotClass in ipairs(classes) do
        widestClass = math.max(widestClass, ARIS.ClientUI.measure(small, lotClass))
        widestRoom = math.max(widestRoom, ARIS.ClientUI.measure(small, lotClass .. "_" .. math.max(1, ARIS.AdminUI.getRoomCount(lotClass))))
    end
    local number = ARIS.ClientUI.measure(small, "00000")
    L.classColumns = {
        column("IGUI_ARIS_Admin_ColType", widestClass),
        column("IGUI_ARIS_Admin_ColSize", ARIS.ClientUI.measure(small, "10x10")),
        column("IGUI_ARIS_Admin_ColUsed", number),
        column("IGUI_ARIS_Admin_ColFree", number),
        column("IGUI_ARIS_Admin_ColTotal", number),
    }

    -- Rooms list
    local widestStatus = 0
    for _, status in pairs(ARIS.ISRVInteriorAdmin.statuses) do
        widestStatus = math.max(widestStatus, ARIS.ClientUI.measure(small, getText(status.key)))
    end
    local widestDate = 0
    for month = 0, 11 do
        widestDate = math.max(widestDate, ARIS.ClientUI.measure(small, os.date("%d-%b-%y %H:%M", 1767225600 + month * 31 * 86400)))
    end
    local widestExpiry = math.max(ARIS.ClientUI.measure(small, getText("IGUI_ARIS_Admin_TimeIn", "365d 23h")),
        ARIS.ClientUI.measure(small, getText("IGUI_ARIS_Admin_StatusExpired")))
    L.roomColumns = {
        column("IGUI_ARIS_Admin_ColRoom", widestRoom, "room"),
        column("IGUI_ARIS_Admin_ColStatus", widestStatus, "status"),
        column("IGUI_ARIS_Admin_ColVehicle", ARIS.ClientUI.measure(small, "0000000000000000"), "vehicle"),
        column("IGUI_ARIS_Admin_ColAssigned", widestDate, "assigned"),
        column("IGUI_ARIS_Admin_ColLastVisited", widestDate, "visited"),
        column("IGUI_ARIS_Admin_ColExpires", widestExpiry, "expires"),
    }

    local columnsWidth = ARIS.AdminUI.columnsWidth
    L.leftW = columnsWidth(L.classColumns)
    -- The details card shows three values side by side, the longest being a date with
    -- its relative time
    local detailsW = 3 * (ARIS.ClientUI.measure(small, ARIS.ISRVInteriorAdmin.formatDate(1767225600) .. " (" .. getText("IGUI_ARIS_Admin_TimeAgo", "365d 23h") .. ")") + L.pad * 2)
    L.rightW = math.max(columnsWidth(L.roomColumns), detailsW)

    local screenW, screenH = ARIS.ClientUI.getScreenSize()
    L.width = L.pad + L.leftW + L.pad + L.rightW + L.pad
    if L.width > screenW - 20 then
        L.width = screenW - 20
        L.rightW = L.width - L.pad * 3 - L.leftW
        -- Too narrow for every column (very large fonts): drop the two link dates, which
        -- the details card still shows
        ARIS.AdminUI.dropColumnsToFit(L.roomColumns, L.rightW, { "visited", "assigned" })
    end

    L.summaryH = L.fontS + L.fontM + L.pad
    L.headerH = L.fontM + 2 + L.fontS + 2 + L.fontS
    L.detailsH = L.pad + L.fontM + L.pad + 3 * (L.fontS * 2 + math.floor(L.pad / 2)) + L.pad + L.ctrlH + L.pad
    local fixedH = L.titleH + L.pad + L.summaryH + L.pad + L.headerH + L.pad + L.ctrlH + L.pad
        + L.rowH + L.pad + L.detailsH + L.pad
    local listRows = 14
    while listRows > 4 and fixedH + listRows * L.rowH > screenH - 20 do
        listRows = listRows - 1
    end
    L.height = fixedH + listRows * L.rowH
    return L
end

---------------------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------------------

function ARIS.ISRVInteriorAdmin:initialise()
    ISCollapsableWindow.initialise(self)
end

function ARIS.ISRVInteriorAdmin:createChildren()
    ISCollapsableWindow.createChildren(self)
    local L = self.layout

    local top = L.titleH + L.pad
    local bodyTop = top + L.summaryH + L.pad

    local buttonY = top + math.floor((L.summaryH - L.ctrlH) / 2)
    self.btnRefresh = ARIS.AdminUI.addTopButton(self, self.width - L.pad, buttonY, L.ctrlH, "IGUI_ARIS_Admin_Refresh", self.onRefresh, "IGUI_ARIS_Admin_RefreshTooltip")
    self.btnVehicles = ARIS.AdminUI.addTopButton(self, self.btnRefresh.x - L.pad, buttonY, L.ctrlH, "IGUI_ARIS_Admin_OpenVehicleManager", self.onOpenVehicleManager, "IGUI_ARIS_Admin_OpenVehicleManagerTooltip")

    -- Left: room types
    self.leftX = L.pad
    self.leftTitleY = bodyTop
    local classListY = bodyTop + L.fontM + L.pad + L.rowH
    self.classList = ARIS.AdminUI.createList(self, self.leftX, classListY, L.leftW, self.height - L.pad - classListY, L,
        L.classColumns, ARIS.ISRVInteriorAdmin.drawClassRow, self.onClassSelected)
    self:addChild(self.classList)

    -- Right: rooms of the selected type
    self.rightX = L.pad + L.leftW + L.pad
    local rightW = L.rightW
    self.headerY = bodyTop
    local filterY = bodyTop + L.headerH + L.pad

    self.lblInfo = ISLabel:new(self.rightX, bodyTop + L.fontM + 2, L.fontS, "", ARIS.AdminUI.colors.text.r, ARIS.AdminUI.colors.text.g, ARIS.AdminUI.colors.text.b, 1, UIFont.Small, true)
    self.lblInfo:initialise()
    self.lblInfo:instantiate()
    self:addChild(self.lblInfo)

    self.lblVehicles = ISLabel:new(self.rightX, bodyTop + L.fontM + 2 + L.fontS + 2, L.fontS, "", ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small, true)
    self.lblVehicles:initialise()
    self.lblVehicles:instantiate()
    self:addChild(self.lblVehicles)

    local showText = getText("IGUI_ARIS_Admin_Show")
    self.filterLabelX = self.rightX
    local comboX = self.rightX + ARIS.ClientUI.measure(UIFont.Small, showText) + L.pad
    local comboW = 0
    for _, filter in ipairs(ARIS.ISRVInteriorAdmin.filters) do
        comboW = math.max(comboW, ARIS.ClientUI.measure(UIFont.Small, getText(filter.key)))
    end
    comboW = comboW + L.ctrlH + ARIS.AdminUI.textPad * 2
    self.filterCombo = ISComboBox:new(comboX, filterY, comboW, L.ctrlH, self, self.onFilterChange)
    self.filterCombo:initialise()
    self.filterCombo:instantiate()
    for _, filter in ipairs(ARIS.ISRVInteriorAdmin.filters) do
        self.filterCombo:addOptionWithData(getText(filter.key), filter.data)
    end
    self:addChild(self.filterCombo)

    local searchText = getText("IGUI_ARIS_Admin_Search")
    self.searchLabelX = comboX + comboW + L.pad * 2
    local searchX = self.searchLabelX + ARIS.ClientUI.measure(UIFont.Small, searchText) + L.pad
    local searchW = math.max(L.ctrlH * 4, self.rightX + rightW - searchX)
    self.searchBox = ISTextEntryBox:new("", searchX, filterY, searchW, L.ctrlH)
    self.searchBox.font = UIFont.Small
    self.searchBox:initialise()
    self.searchBox:instantiate()
    self.searchBox:setClearButton(true)
    self.searchBox:setPlaceholderText(getText("IGUI_ARIS_Admin_SearchPlaceholder"))
    self.searchBox.target = self
    self.searchBox.onTextChangeFunction = ARIS.ISRVInteriorAdmin.onSearchChange
    self:addChild(self.searchBox)
    self.filterY = filterY

    local detailsY = self.height - L.pad - L.detailsH
    local roomListY = filterY + L.ctrlH + L.pad + L.rowH
    self.roomList = ARIS.AdminUI.createList(self, self.rightX, roomListY, rightW, detailsY - L.pad - roomListY, L,
        L.roomColumns, ARIS.ISRVInteriorAdmin.drawRoomRow, self.onRoomSelected)
    self:addChild(self.roomList)

    -- Details of the selected room, with the admin actions along its bottom
    self.details = ISPanel:new(self.rightX, detailsY, rightW, L.detailsH)
    self.details:initialise()
    self.details:instantiate()
    self.details.backgroundColor = ARIS.AdminUI.colors.panel
    self.details.borderColor = ARIS.AdminUI.colors.panelBorder
    local window = self
    self.details.prerender = function(panel)
        ISPanel.prerender(panel)
        window:drawDetails(panel)
    end
    self:addChild(self.details)

    local buttonY = L.detailsH - L.pad - L.ctrlH
    local buttonX = L.pad
    local function addButton(textKey, onClick)
        local button = ISButton:new(buttonX, buttonY, 0, L.ctrlH, getText(textKey), self, onClick)
        button:initialise()
        button:instantiate()
        button:setWidthToTitle(ARIS.ClientUI.buttonMinWidth)
        self.details:addChild(button)
        buttonX = buttonX + button.width + L.pad
        return button
    end
    self.btnTeleportRoom = addButton("IGUI_ARIS_Admin_TeleportRoom", self.onTeleportRoom)
    self.btnTeleportVehicle = addButton("IGUI_ARIS_Admin_TeleportVehicle", self.onTeleportVehicle)
    self.btnUnlink = addButton("IGUI_ARIS_Admin_Unlink", self.onUnlink)
    self.btnUnlink.textColor = {r = ARIS.AdminUI.colors.bad.r, g = ARIS.AdminUI.colors.bad.g, b = ARIS.AdminUI.colors.bad.b, a = 1}

    self:populateClasses()
    self:refreshData(true)
end

-- One row per room type, plus "All types" on top
function ARIS.ISRVInteriorAdmin:populateClasses()
    self.classList:clear()
    self.classList:addItem(getText("IGUI_ARIS_Admin_AllTypes"), { lotClass = ARIS.ISRVInteriorAdmin.allClasses })
    for _, lotClass in ipairs(self.classes) do
        local item = self.classList:addItem(lotClass, { lotClass = lotClass })
        if not ARIS.lots[lotClass] then
            item.tooltip = getText("IGUI_ARIS_Admin_UndefinedType")
        elseif ARIS.AdminUI.getRoomCount(lotClass) == 0 then
            item.tooltip = getText("IGUI_ARIS_Admin_NoRooms")
        elseif not self.vehiclesByClass[lotClass] then
            item.tooltip = getText("IGUI_ARIS_Admin_NoVehicles") .. "\n\n" .. ARIS.AdminUI.getEntryTooltip(lotClass)
        else
            item.tooltip = ARIS.AdminUI.getEntryTooltip(lotClass)
        end
    end
    self:selectClassRow()
end

function ARIS.ISRVInteriorAdmin:selectClassRow()
    for i, item in ipairs(self.classList.items) do
        if item.item.lotClass == self.selectedClass then
            self.classList.selected = i
            self.classList:ensureVisible(i)
            return
        end
    end
end

-- Counts occupied rooms per class from the database and notes whether any room was
-- linked or released since the last check. Returns true when something changed.
function ARIS.ISRVInteriorAdmin:scanData()
    local used = {}
    local snapshot = {}
    local missing = 0
    local changed = false
    for lotID, link in pairs(ARIS.dbByLotID or {}) do
        local lotClass = ARIS.getLotClassID(lotID)
        if lotClass then
            used[lotClass] = (used[lotClass] or 0) + 1
        else
            missing = missing + 1
        end
        local vehicleID = type(link) == "table" and link.VehicleID or true
        snapshot[lotID] = vehicleID
        if self.snapshot[lotID] ~= vehicleID then changed = true end
    end
    if not changed then
        for lotID, _ in pairs(self.snapshot) do
            if snapshot[lotID] == nil then
                changed = true
                break
            end
        end
    end
    self.usedCounts = used
    self.missingCount = missing
    self.snapshot = snapshot
    return changed
end

function ARIS.ISRVInteriorAdmin:refreshData(force)
    local waiting = not ARIS.dbByLotID or not ARIS.dbByVehicleID
    if waiting and ARIS.ClientCheckDbExist then
        ARIS.ClientCheckDbExist()     -- asks the server for the data
    end
    local waitingChanged = waiting ~= self.waiting
    self.waiting = waiting

    if self.vehiclesVersion ~= ARIS.vehiclesDataVersion then
        self:onVehiclesChanged()
    end

    local changed = self:scanData()
    local filter = self.filterCombo:getOptionData(self.filterCombo.selected)
    -- Rooms pass their expiry without any change to the data
    if force or changed or waitingChanged or filter == "expired" then
        self:populateRooms(not force)
    end
    self:updateButtons()
end

function ARIS.ISRVInteriorAdmin:roomMatches(info, filter, search)
    if filter == "used" and info.status == "free" then return false end
    if filter == "free" and info.status ~= "free" then return false end
    if filter == "expired" and info.status ~= "expired" then return false end
    if search ~= "" then
        if string.find(string.lower(info.lotID), search) then return true end
        if info.vehicleID and string.find(ARIS.ISRVInteriorAdmin.formatID(info.vehicleID), search) then return true end
        return false
    end
    return true
end

-- Lists the rooms of the selected type that pass the filter and search. keepScroll
-- keeps the list where it is when the data changed under it.
function ARIS.ISRVInteriorAdmin:populateRooms(keepScroll)
    local list = self.roomList
    local yScroll = list:getYScroll()
    list:clear()
    list.selected = 0
    list.smoothScrollTargetY = nil
    list.smoothScrollY = nil

    if not self.waiting then
        local classes = self.classes
        if self.selectedClass ~= ARIS.ISRVInteriorAdmin.allClasses then classes = { self.selectedClass } end
        local filter = self.filterCombo:getOptionData(self.filterCombo.selected) or "all"
        local search = self.searchText or ""
        local now = getTimestamp()
        for _, lotClass in ipairs(classes) do
            for lotIndex = 1, ARIS.AdminUI.getRoomCount(lotClass) do
                local info = ARIS.ISRVInteriorAdmin.getRoomInfo(lotClass, lotIndex, now)
                if info and self:roomMatches(info, filter, search) then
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

-- Shows a room, or a whole type when lotID is nil. With neither, shows every room of
-- every type.
function ARIS.ISRVInteriorAdmin:selectRoom(lotID, lotClass)
    local roomClass = ARIS.getLotClassID(lotID)
    if roomClass then
        lotClass = roomClass
        self.selectedLotID = lotID
    end
    local known = false
    for _, c in ipairs(self.classes) do
        if c == lotClass then known = true end
    end
    self.selectedClass = known and lotClass or ARIS.ISRVInteriorAdmin.allClasses
    self.filterCombo:selectData("all")
    self:selectClassRow()
    self:updateHeader()
    self:populateRooms(false)
    self:updateButtons()
end

function ARIS.ISRVInteriorAdmin:updateHeader()
    local L = self.layout
    local text, tooltip
    if self.selectedClass == ARIS.ISRVInteriorAdmin.allClasses then
        local models = 0
        for _, _ in pairs(ARIS.vehiclesData or {}) do models = models + 1 end
        text = getText("IGUI_ARIS_Admin_Vehicles", models)
    else
        local names = self.vehiclesByClass[self.selectedClass]
        if names then
            text = getText("IGUI_ARIS_Admin_Vehicles", #names) .. ": " .. table.concat(names, ", ")
            tooltip = table.concat(names, "\n")
        else
            text = getText("IGUI_ARIS_Admin_NoVehicles")
        end
    end
    local fitted = ARIS.ClientUI.fitText(UIFont.Small, text, L.rightW)
    self.lblVehicles:setName(fitted)
    if fitted ~= text and tooltip then
        self.lblVehicles:setTooltip(tooltip)
    else
        self.lblVehicles:setTooltip(nil)
    end
    if self.selectedClass ~= ARIS.ISRVInteriorAdmin.allClasses and not self.vehiclesByClass[self.selectedClass] then
        self.lblVehicles:setColor(ARIS.AdminUI.colors.bad.r, ARIS.AdminUI.colors.bad.g, ARIS.AdminUI.colors.bad.b)
    else
        self.lblVehicles:setColor(ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b)
    end
end

-- The Vehicle Manager changed which vehicles use which room type: the types listed, the
-- vehicles shown per type and the warnings on the rows all depend on it
function ARIS.ISRVInteriorAdmin:onVehiclesChanged()
    self.vehiclesVersion = ARIS.vehiclesDataVersion
    self.vehiclesByClass = ARIS.AdminUI.getVehiclesByClass()
    self.classes = ARIS.AdminUI.getSortedClasses()
    local known = self.selectedClass == ARIS.ISRVInteriorAdmin.allClasses
    for _, lotClass in ipairs(self.classes) do
        if lotClass == self.selectedClass then known = true end
    end
    if not known then
        self.selectedClass = ARIS.ISRVInteriorAdmin.allClasses
    end
    self:populateClasses()
    self:updateHeader()
    if not known then
        self:populateRooms(false)
    end
end

function ARIS.ISRVInteriorAdmin:onOpenVehicleManager()
    local lotClass = self.selectedClass ~= ARIS.ISRVInteriorAdmin.allClasses and self.selectedClass or nil
    ARIS.openRVVehicleAdmin(self.playerNum, nil, lotClass)
end

function ARIS.ISRVInteriorAdmin:getSelectedInfo()
    local lotClass, lotIndex = ARIS.getLotClassID(self.selectedLotID)
    if not lotClass then return nil end
    return ARIS.ISRVInteriorAdmin.getRoomInfo(lotClass, lotIndex)
end

function ARIS.ISRVInteriorAdmin:updateButtons()
    local playerObj = getSpecificPlayer(self.playerNum)
    local info = self:getSelectedInfo()
    local canTeleport = ARIS.AdminUI.canTeleport(playerObj)
    local noTeleport = not canTeleport and getText("IGUI_ARIS_Admin_NoTeleportPermission") or nil

    self.btnTeleportRoom:setEnable(info ~= nil and canTeleport)
    self.btnTeleportRoom:setTooltip(noTeleport)
    local hasLocation = info ~= nil and info.vehicle ~= nil and type(info.vehicle.LastLocationX) == "number"
    self.btnTeleportVehicle:setEnable(hasLocation and canTeleport)
    self.btnTeleportVehicle:setTooltip(noTeleport)
    self.btnUnlink:setEnable(info ~= nil and info.link ~= nil)
end

---------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------



-- doDrawItem of the room types list; self is the list
function ARIS.ISRVInteriorAdmin.drawClassRow(list, y, item, alt)
    local h = list.itemheight
    if y + list:getYScroll() + h < 0 or y + list:getYScroll() >= list.height then
        return y + h
    end
    local window = list.adminWindow
    local lotClass = item.item.lotClass
    ARIS.AdminUI.drawRowBackground(list, y, item)

    local total, used, sizeText
    if lotClass == ARIS.ISRVInteriorAdmin.allClasses then
        total, used = 0, 0
        for _, c in ipairs(window.classes) do
            total = total + ARIS.AdminUI.getRoomCount(c)
            used = used + (window.usedCounts[c] or 0)
        end
        sizeText = ""
    else
        total = ARIS.AdminUI.getRoomCount(lotClass)
        used = window.usedCounts[lotClass] or 0
        local w, hgt = ARIS.AdminUI.getRoomSize(ARIS.lots[lotClass])
        sizeText = w and (w .. "x" .. hgt) or "-"
    end
    local free = math.max(0, total - used)

    local nameColor = ARIS.AdminUI.colors.text
    if lotClass == ARIS.ISRVInteriorAdmin.allClasses then
        nameColor = ARIS.AdminUI.colors.accent
    elseif total == 0 or not window.vehiclesByClass[lotClass] then
        nameColor = ARIS.AdminUI.colors.bad
    end
    ARIS.AdminUI.drawCell(list, 1, y, item.text, nameColor)
    ARIS.AdminUI.drawCell(list, 2, y, sizeText, ARIS.AdminUI.colors.dim)
    if window.waiting then
        ARIS.AdminUI.drawCell(list, 3, y, "-", ARIS.AdminUI.colors.dim)
        ARIS.AdminUI.drawCell(list, 4, y, "-", ARIS.AdminUI.colors.dim)
    else
        ARIS.AdminUI.drawCell(list, 3, y, tostring(used), used > 0 and ARIS.AdminUI.colors.used or ARIS.AdminUI.colors.dim)
        ARIS.AdminUI.drawCell(list, 4, y, tostring(free), free > 0 and ARIS.AdminUI.colors.free or ARIS.AdminUI.colors.bad)
    end
    ARIS.AdminUI.drawCell(list, 5, y, tostring(total), ARIS.AdminUI.colors.text)

    -- Occupancy bar along the bottom of the row
    if total > 0 and not window.waiting then
        local barW = list:getWidth() - 2
        local filled = math.floor(barW * math.min(1, used / total))
        list:drawRect(1, y + h - 3, barW, 2, 0.25, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b)
        if filled > 0 then
            list:drawRect(1, y + h - 3, filled, 2, 0.85, ARIS.AdminUI.colors.used.r, ARIS.AdminUI.colors.used.g, ARIS.AdminUI.colors.used.b)
        end
    end
    return y + h
end

-- doDrawItem of the rooms list; values are read live so dates and links stay current
function ARIS.ISRVInteriorAdmin.drawRoomRow(list, y, item, alt)
    local h = list.itemheight
    if y + list:getYScroll() + h < 0 or y + list:getYScroll() >= list.height then
        return y + h
    end
    local data = item.item
    local now = getTimestamp()
    local info = ARIS.ISRVInteriorAdmin.getRoomInfo(data.lotClass, data.lotIndex, now)
    if not info then return y + h end
    ARIS.AdminUI.drawRowBackground(list, y, item)

    local status = ARIS.ISRVInteriorAdmin.statuses[info.status]
    ARIS.AdminUI.drawCell(list, "room", y, info.lotID, ARIS.AdminUI.colors.text)
    ARIS.AdminUI.drawCell(list, "status", y, getText(status.key), status.color)
    if info.link then
        ARIS.AdminUI.drawCell(list, "vehicle", y, ARIS.ISRVInteriorAdmin.formatID(info.vehicleID), ARIS.AdminUI.colors.text)
        ARIS.AdminUI.drawCell(list, "assigned", y, ARIS.ISRVInteriorAdmin.formatDate(info.link.AssignedDateTime), ARIS.AdminUI.colors.dim)
        ARIS.AdminUI.drawCell(list, "visited", y, info.link.LastVisitedDateTime and ARIS.ISRVInteriorAdmin.formatDate(info.link.LastVisitedDateTime) or getText("IGUI_ARIS_Admin_Never"), ARIS.AdminUI.colors.dim)
        if info.expiry then
            if info.expiry < now then
                ARIS.AdminUI.drawCell(list, "expires", y, getText("IGUI_ARIS_Admin_StatusExpired"), ARIS.AdminUI.colors.bad)
            else
                ARIS.AdminUI.drawCell(list, "expires", y, getText("IGUI_ARIS_Admin_TimeIn", ARIS.ISRVInteriorAdmin.formatSpan(info.expiry - now)), ARIS.AdminUI.colors.text)
            end
        else
            ARIS.AdminUI.drawCell(list, "expires", y, getText("IGUI_ARIS_Admin_Never"), ARIS.AdminUI.colors.dim)
        end
    else
        for _, id in ipairs({ "vehicle", "assigned", "visited", "expires" }) do
            ARIS.AdminUI.drawCell(list, id, y, "-", ARIS.AdminUI.colors.dim)
        end
    end
    return y + h
end

-- Stat tiles across the top, and the selected type's title above the rooms list
function ARIS.ISRVInteriorAdmin:prerender()
    ISCollapsableWindow.prerender(self)
    local L = self.layout
    local top = L.titleH + L.pad

    local total, used = 0, 0
    for _, lotClass in ipairs(self.classes) do
        total = total + ARIS.AdminUI.getRoomCount(lotClass)
        used = used + (self.usedCounts[lotClass] or 0)
    end
    local tiles = {
        { key = "IGUI_ARIS_Admin_StatTypes", value = tostring(#self.classes), color = ARIS.AdminUI.colors.text },
        { key = "IGUI_ARIS_Admin_StatTotal", value = tostring(total), color = ARIS.AdminUI.colors.text },
        { key = "IGUI_ARIS_Admin_StatUsed", value = self.waiting and "-" or tostring(used), color = ARIS.AdminUI.colors.used },
        { key = "IGUI_ARIS_Admin_StatFree", value = self.waiting and "-" or tostring(math.max(0, total - used)), color = ARIS.AdminUI.colors.free },
    }
    if self.missingCount > 0 then
        table.insert(tiles, { key = "IGUI_ARIS_Admin_StatMissing", value = tostring(self.missingCount), color = ARIS.AdminUI.colors.bad })
    end
    local x = ARIS.AdminUI.drawTiles(self, L.pad, top, tiles, L)
    if self.waiting then
        self:drawText(getText("IGUI_ARIS_Admin_Waiting"), x, top + (L.summaryH - L.fontS) / 2, ARIS.AdminUI.colors.bad.r, ARIS.AdminUI.colors.bad.g, ARIS.AdminUI.colors.bad.b, 1, UIFont.Small)
    end

    -- Left title
    self:drawText(getText("IGUI_ARIS_Admin_RoomTypes"), self.leftX, self.leftTitleY, ARIS.AdminUI.colors.text.r, ARIS.AdminUI.colors.text.g, ARIS.AdminUI.colors.text.b, 1, UIFont.Medium)

    -- Right title and a line about the selected type
    local title, line
    if self.selectedClass == ARIS.ISRVInteriorAdmin.allClasses then
        title = getText("IGUI_ARIS_Admin_AllTypes")
        line = getText("IGUI_ARIS_Admin_StatUsed") .. ": " .. (self.waiting and "-" or used) .. " / " .. total
    else
        title = self.selectedClass
        local lot = ARIS.lots[self.selectedClass]
        if not lot then
            line = getText("IGUI_ARIS_Admin_UndefinedType")
        elseif ARIS.AdminUI.getRoomCount(self.selectedClass) == 0 then
            line = getText("IGUI_ARIS_Admin_NoRooms")
        else
            local w, h = ARIS.AdminUI.getRoomSize(lot)
            local classUsed = self.usedCounts[self.selectedClass] or 0
            line = getText("IGUI_ARIS_Admin_Size") .. ": " .. w .. "x" .. h
                .. "     " .. getText("IGUI_ARIS_Admin_Entry") .. ": " .. ARIS.AdminUI.getEntryText(self.selectedClass)
                .. "     " .. getText("IGUI_ARIS_Admin_StatUsed") .. ": " .. (self.waiting and "-" or classUsed)
                .. " / " .. ARIS.AdminUI.getRoomCount(self.selectedClass)
        end
    end
    self:drawText(title, self.rightX, self.headerY, ARIS.AdminUI.colors.accent.r, ARIS.AdminUI.colors.accent.g, ARIS.AdminUI.colors.accent.b, 1, UIFont.Medium)
    -- A label, so hovering it shows the vehicle parts the type is entered through
    self.lblInfo:setName(ARIS.ClientUI.fitText(UIFont.Small, line, L.rightW))
    self.lblInfo:setTooltip(self.selectedClass ~= ARIS.ISRVInteriorAdmin.allClasses and ARIS.AdminUI.getEntryTooltip(self.selectedClass) or nil)

    -- Labels in front of the filter controls
    local labelY = self.filterY + (L.ctrlH - L.fontS) / 2
    self:drawText(getText("IGUI_ARIS_Admin_Show"), self.filterLabelX, labelY, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
    self:drawText(getText("IGUI_ARIS_Admin_Search"), self.searchLabelX, labelY, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
end

function ARIS.ISRVInteriorAdmin:render()
    ISCollapsableWindow.render(self)
    -- Note over an empty rooms list
    if #self.roomList.items == 0 then
        local text = self.waiting and getText("IGUI_ARIS_Admin_Waiting") or getText("IGUI_ARIS_Admin_NoMatch")
        self:drawTextCentre(text, self.roomList.x + self.roomList.width / 2, self.roomList.y + self.layout.rowH, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
    end
end

-- The selected room's details: three rows of three label/value pairs
function ARIS.ISRVInteriorAdmin:drawDetails(panel)
    local L = self.layout
    local now = getTimestamp()
    local info = self:getSelectedInfo()
    local contentH = L.detailsH - L.pad - L.ctrlH
    if not info then
        panel:drawTextCentre(getText("IGUI_ARIS_Admin_SelectRoom"), panel.width / 2, (contentH - L.fontS) / 2, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
        return
    end

    local status = ARIS.ISRVInteriorAdmin.statuses[info.status]
    local title = getText("IGUI_ARIS_Admin_RoomTitle", info.lotID)
    panel:drawText(title, L.pad, L.pad, ARIS.AdminUI.colors.text.r, ARIS.AdminUI.colors.text.g, ARIS.AdminUI.colors.text.b, 1, UIFont.Medium)
    local statusX = L.pad + ARIS.ClientUI.measure(UIFont.Medium, title) + L.pad * 2
    local statusY = L.pad + (L.fontM - L.fontS) / 2
    local statusText = getText(status.key)
    panel:drawText(statusText, statusX, statusY, status.color.r, status.color.g, status.color.b, 1, UIFont.Small)
    -- Why an expired or broken room is flagged
    local note
    if info.status == "expired" then
        note = getText("IGUI_ARIS_Admin_ExpiredNote")
    elseif info.status == "broken" then
        note = getText("IGUI_ARIS_Admin_BrokenNote")
    end
    if note then
        local noteX = statusX + ARIS.ClientUI.measure(UIFont.Small, statusText) + L.pad
        panel:drawText(ARIS.ClientUI.fitText(UIFont.Small, note, panel.width - noteX - L.pad), noteX, statusY, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
    end

    local room, lot = info.room, info.lot
    local offset = lot.teleportOffset or { x = 0, y = 0 }
    local roomZ = room.sz or 0
    local area = room.sx .. "," .. room.sy .. " - " .. room.ex .. "," .. room.ey .. " (z " .. roomZ .. ")"
    local teleport = ARIS.ISRVInteriorAdmin.formatCoord(room.sx + offset.x, room.sy + offset.y, roomZ)
    local generator = "-"
    if lot.genX and lot.genY and lot.genFloor then
        generator = ARIS.ISRVInteriorAdmin.formatCoord(room.sx + lot.genX, room.sy + lot.genY, roomZ + lot.genFloor)
    end

    local vehicleID, location, updated = "-", "-", "-"
    local assigned, visited, expires = "-", "-", "-"
    local expiresColor = ARIS.AdminUI.colors.text
    if info.link then
        vehicleID = ARIS.ISRVInteriorAdmin.formatID(info.vehicleID)
        if info.vehicle then
            location = ARIS.ISRVInteriorAdmin.formatCoord(info.vehicle.LastLocationX, info.vehicle.LastLocationY, info.vehicle.LastLocationZ)
            updated = ARIS.ISRVInteriorAdmin.formatDateRelative(info.vehicle.LastLocationUpdateDateTime, now)
        else
            location = getText("IGUI_ARIS_Admin_Missing")
        end
        assigned = ARIS.ISRVInteriorAdmin.formatDateRelative(info.link.AssignedDateTime, now)
        visited = info.link.LastVisitedDateTime and ARIS.ISRVInteriorAdmin.formatDateRelative(info.link.LastVisitedDateTime, now) or getText("IGUI_ARIS_Admin_Never")
        expires = getText("IGUI_ARIS_Admin_Never")
        if info.expiry then
            expires = ARIS.ISRVInteriorAdmin.formatDateRelative(info.expiry, now)
            if info.expiry < now then
                expiresColor = ARIS.AdminUI.colors.bad
            end
        end
    end

    local cells = {
        { "IGUI_ARIS_Admin_Area", area }, { "IGUI_ARIS_Admin_TeleportSpot", teleport }, { "IGUI_ARIS_Admin_Generator", generator },
        { "IGUI_ARIS_Admin_VehicleID", vehicleID }, { "IGUI_ARIS_Admin_VehicleLocation", location, info.link and not info.vehicle and ARIS.AdminUI.colors.bad }, { "IGUI_ARIS_Admin_LocationUpdated", updated },
        { "IGUI_ARIS_Admin_Assigned", assigned }, { "IGUI_ARIS_Admin_LastVisited", visited }, { "IGUI_ARIS_Admin_Expires", expires, expiresColor },
    }
    local cellW = math.floor((panel.width - L.pad * 2) / 3)
    local rowH = L.fontS * 2 + math.floor(L.pad / 2)
    local gridY = L.pad + L.fontM + L.pad
    for i, cell in ipairs(cells) do
        local column = (i - 1) % 3
        local row = math.floor((i - 1) / 3)
        local cx = L.pad + column * cellW
        local cy = gridY + row * rowH
        local color = cell[3] or ARIS.AdminUI.colors.text
        panel:drawText(getText(cell[1]), cx, cy, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
        panel:drawText(ARIS.ClientUI.fitText(UIFont.Small, cell[2], cellW - L.pad), cx, cy + L.fontS, color.r, color.g, color.b, 1, UIFont.Small)
    end
end

---------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------

function ARIS.ISRVInteriorAdmin:update()
    ISCollapsableWindow.update(self)
    local now = getTimestampMs()
    if now - self.lastScanMs >= ARIS.ISRVInteriorAdmin.scanIntervalMs then
        self.lastScanMs = now
        self:refreshData(false)
    end
end

function ARIS.ISRVInteriorAdmin:onClassSelected(data)
    if not data or data.lotClass == self.selectedClass then return end
    self.selectedClass = data.lotClass
    -- Keep the selected room only if the new list can show it
    if data.lotClass ~= ARIS.ISRVInteriorAdmin.allClasses and ARIS.getLotClassID(self.selectedLotID) ~= data.lotClass then
        self.selectedLotID = nil
    end
    self:updateHeader()
    self:populateRooms(false)
    self:updateButtons()
end

function ARIS.ISRVInteriorAdmin:onRoomSelected(data)
    if not data then return end
    self.selectedLotID = data.lotID
    self:updateButtons()
end

function ARIS.ISRVInteriorAdmin:onFilterChange()
    self:populateRooms(false)
end

-- onTextChangeFunction of the search box; self is the window
function ARIS.ISRVInteriorAdmin:onSearchChange()
    -- Room and vehicle IDs only hold letters, digits and "_", so dropping everything
    -- else leaves no pattern characters for string.find
    local text = string.lower(self.searchBox:getInternalText() or "")
    text = text:gsub("[^%w_]", "")
    if text ~= self.searchText then
        self.searchText = text
        self:populateRooms(false)
    end
end

function ARIS.ISRVInteriorAdmin:onRefresh()
    if ARIS.ClientForceSync then
        ARIS.ClientForceSync()
    end
    self:refreshData(true)
end

function ARIS.ISRVInteriorAdmin:teleportTo(x, y, z)
    local playerObj = getSpecificPlayer(self.playerNum)
    if not playerObj or not ARIS.AdminUI.canTeleport(playerObj) then return end
    if isClient() then
        SendCommandToServer("/teleportto " .. tostring(x) .. "," .. tostring(y) .. "," .. tostring(z))
    else
        playerObj:teleportTo(x, y, z)
    end
end

-- Onto the square the Enter RV action uses
function ARIS.ISRVInteriorAdmin:onTeleportRoom()
    local info = self:getSelectedInfo()
    if not info then return end
    local offset = info.lot.teleportOffset or { x = 0, y = 0 }
    self:teleportTo(info.room.sx + offset.x, info.room.sy + offset.y, info.room.sz or 0)
end

-- Onto the vehicle's last recorded position
function ARIS.ISRVInteriorAdmin:onTeleportVehicle()
    local info = self:getSelectedInfo()
    if not info or not info.vehicle or type(info.vehicle.LastLocationX) ~= "number" then return end
    self:teleportTo(info.vehicle.LastLocationX + 0.5, info.vehicle.LastLocationY + 0.5, info.vehicle.LastLocationZ or 0)
end

-- Same confirmation and server command as the Unlink Lot context menu option
function ARIS.ISRVInteriorAdmin:onUnlink()
    local info = self:getSelectedInfo()
    if not info or not info.link then return end
    local message = getText("IGUI_ARIS_Admin_ConfirmUnlink", info.lotID, ARIS.ISRVInteriorAdmin.formatID(info.vehicleID))
    ARIS.dialogueConfirm(self.playerNum, message, "unlinkLot", info.lotID)
end

function ARIS.ISRVInteriorAdmin:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if ARIS.adminManager_instance == self then
        ARIS.adminManager_instance = nil
    end
end

function ARIS.ISRVInteriorAdmin:new(x, y, playerNum, classes, layout)
    local o = ISCollapsableWindow:new(x, y, layout.width, layout.height)
    setmetatable(o, self)
    self.__index = self
    o.playerNum = playerNum
    o.classes = classes
    o.layout = layout
    o.vehiclesByClass = ARIS.AdminUI.getVehiclesByClass()
    o.vehiclesVersion = ARIS.vehiclesDataVersion
    o.selectedClass = ARIS.ISRVInteriorAdmin.allClasses
    o.selectedLotID = nil
    o.searchText = ""
    o.usedCounts = {}
    o.missingCount = 0
    o.snapshot = {}
    o.waiting = false
    o.lastScanMs = 0
    o.title = getText("IGUI_ARIS_Admin_Title")
    o.backgroundColor = {r = 0.08, g = 0.08, b = 0.11, a = 0.96}
    o.borderColor = {r = 0.4, g = 0.4, b = 0.4, a = 1}
    o.moveWithMouse = true
    o.pin = true
    o:setResizable(false)
    o:setDrawFrame(true)
    return o
end

-- Opens the window. lotID selects that room; lotClass alone selects that room type;
-- with neither, it lists every room of every type.
function ARIS.openRVInteriorAdmin(playerNum, lotID, lotClass)
    local playerObj = getSpecificPlayer(playerNum)
    if not ARIS.AdminUI.canOpen(playerObj) then return end
    if ARIS.adminManager_instance then
        ARIS.adminManager_instance:close()
    end
    local classes = ARIS.AdminUI.getSortedClasses()
    local layout = ARIS.ISRVInteriorAdmin.computeLayout(classes)
    local x, y = ARIS.ClientUI.centerOnScreen(layout.width, layout.height)
    local ui = ARIS.ISRVInteriorAdmin:new(x, y, playerNum, classes, layout)
    ui:initialise()
    ui:addToUIManager()
    ui:selectRoom(lotID, lotClass)
    ARIS.adminManager_instance = ui
    return ui
end
