-- Admin window for which room type (lot class) each vehicle uses.
--
-- Map mods give vehicles a default room type. Here admins can override it for any vehicle
-- the game has loaded: give a vehicle another room type, give one that has none a room
-- type, or take a vehicle's RV interior away. The server keeps the overrides (server/ARIS_Server_VehicleOverrides.lua):
-- it saves them with the world and to a .json file, and sends them to every player.
--
-- The left list shows each room type with how many vehicle models use it; selecting one
-- lists those vehicles on the right. The selected vehicle's settings sit underneath,
-- where its room type can be changed.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISComboBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISLabel"
require "Vehicles/ISUI/ISUI3DScene"
require "ARIS_Client_UI_Utilities"
require "ISUI/ARIS_ISAdminCommon"

ARIS.ISRVVehicleAdmin = ISCollapsableWindow:derive("ARIS.ISRVVehicleAdmin")

ARIS.ISRVVehicleAdmin.allVehicles = "*"         -- class data of the "All vehicles" row
ARIS.ISRVVehicleAdmin.noInterior = "-"          -- class data of the "No RV interior" row
ARIS.ISRVVehicleAdmin.pendingTimeoutMs = 5000   -- how long to wait for the server to confirm a change
-- The 3D preview starts each vehicle from the same view. The vanilla vehicle editor shows
-- whole vehicles in 150x100 views at zoom 4; the preview is at least that big.
ARIS.ISRVVehicleAdmin.previewZoom = 4
ARIS.ISRVVehicleAdmin.previewRotation = { 30.0, 135.0, 0.0 }   -- the attachment editor's view: from above, front corner

ARIS.ISRVVehicleAdmin.filters = {
    { data = "all", key = "IGUI_ARIS_VehAdmin_FilterAll" },
    { data = "admin", key = "IGUI_ARIS_VehAdmin_FilterAdmin" },
    { data = "default", key = "IGUI_ARIS_VehAdmin_FilterDefault" },
    { data = "problems", key = "IGUI_ARIS_VehAdmin_FilterProblems" },
}

ARIS.ISRVVehicleAdmin.sourceKeys = {
    admin = "IGUI_ARIS_VehAdmin_SourceAdmin",
    map = "IGUI_ARIS_VehAdmin_SourceMap",
}

ARIS.ISRVVehicleAdmin.problemKeys = {
    notLoaded = "IGUI_ARIS_VehAdmin_ProblemNotLoaded",
    noRooms = "IGUI_ARIS_Admin_NoRooms",
    unknownType = "IGUI_ARIS_VehAdmin_ProblemUnknownType",
    noDoor = "IGUI_ARIS_VehAdmin_ProblemNoDoor",
    noSeat = "IGUI_ARIS_VehAdmin_ProblemNoSeat",
    noEntry = "IGUI_ARIS_VehAdmin_ProblemNoEntry",
}

-- Why a vehicle can't get into a room type (ARIS.AdminUI.canEnterWith), as a chooser option suffix
-- and as the note under the chooser
ARIS.ISRVVehicleAdmin.noWayIn = {
    noDoor = { choice = "IGUI_ARIS_VehAdmin_ChoiceNoDoor", note = "IGUI_ARIS_VehAdmin_NoteNoDoor" },
    noSeat = { choice = "IGUI_ARIS_VehAdmin_ChoiceNoSeat", note = "IGUI_ARIS_VehAdmin_NoteNoSeat" },
    noEntry = { choice = "IGUI_ARIS_VehAdmin_ChoiceNoEntry", note = "IGUI_ARIS_VehAdmin_NoteNoEntry" },
}

---------------------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------------------

function ARIS.ISRVVehicleAdmin.displayNameOf(script)
    local carName = script:getCarModelName() or script:getName()
    return getTextOrNull("IGUI_VehicleName" .. carName) or script:getName()
end

-- What is wrong with a vehicle's setting, or nil: not in the game, a room type with no
-- rooms, or a room type the vehicle has no way into (no matching door, no seats)
function ARIS.ISRVVehicleAdmin.getProblem(entry)
    if not entry.loaded then return "notLoaded" end
    if entry.current and ARIS.AdminUI.getRoomCount(entry.current) == 0 then
        return ARIS.lots[entry.current] and "noRooms" or "unknownType"
    end
    if entry.current then
        local canEnter, why = ARIS.AdminUI.canEnterWith(entry.script, entry.current)
        if not canEnter then return why end
    end
    return nil
end

-- A problem with the room type a vehicle uses, rather than with the vehicle itself
function ARIS.ISRVVehicleAdmin.isRoomTypeProblem(problem)
    return problem ~= nil and problem ~= "notLoaded"
end

-- A room type in the chooser: "3x3normal  (3x3, 200 rooms, rear door)", marked when the
-- vehicle (script) has no way into it
function ARIS.ISRVVehicleAdmin.choiceText(lotClass, script)
    local text = getText("IGUI_ARIS_VehAdmin_ChoiceClass", lotClass, ARIS.AdminUI.getSizeText(lotClass), ARIS.AdminUI.getRoomCount(lotClass),
        string.lower(ARIS.AdminUI.getEntryText(lotClass) or ""))
    local canEnter, why = ARIS.AdminUI.canEnterWith(script, lotClass)
    if not canEnter then
        text = getText(ARIS.ISRVVehicleAdmin.noWayIn[why].choice, text)
    end
    return text, why
end

-- One entry per vehicle: every vehicle the game has loaded, plus vehicles that an
-- override names but the game hasn't loaded (a removed mod, or a typo in the .json file).
-- Map mods list vehicles from many optional mods; the ones not installed are left out.
function ARIS.ISRVVehicleAdmin.collectVehicles()
    local scripts = ARIS.getVehicleScriptSet()
    local names, seen = {}, {}
    local function add(name)
        if not seen[name] then
            seen[name] = true
            table.insert(names, name)
        end
    end
    for name, _ in pairs(scripts) do add(name) end
    for name, _ in pairs(ARIS.vehicleOverrides or {}) do add(name) end

    local entries = {}
    for _, name in ipairs(names) do
        local script = scripts[name]
        local defaultClass, defaultSource = ARIS.getVehicleDefault(name)
        local override = ARIS.vehicleOverrides[name]
        local current = ARIS.vehiclesData[name]
        local entry = {
            name = name,
            displayName = script and ARIS.ISRVVehicleAdmin.displayNameOf(script) or name,
            script = script,
            loaded = script ~= nil,
            defaultClass = defaultClass,
            defaultSource = defaultSource,
            override = override,          -- nil, false (no RV interior) or a lot class
            current = current,            -- the room type it uses now, or nil
            source = (override ~= nil and "admin") or (current and defaultSource) or nil,
        }
        entry.problem = ARIS.ISRVVehicleAdmin.getProblem(entry)
        entry.search = string.lower(entry.displayName .. " " .. name)
        table.insert(entries, entry)
    end
    table.sort(entries, function(a, b)
        local da, db = string.lower(a.displayName), string.lower(b.displayName)
        if da ~= db then return da < db end
        return a.name < b.name
    end)
    return entries
end

-- Search text as a plain string.find pattern
ARIS.ISRVVehicleAdmin.patternMagic = { ["^"] = true, ["$"] = true, ["("] = true, [")"] = true, ["%"] = true, ["."] = true,
    ["["] = true, ["]"] = true, ["*"] = true, ["+"] = true, ["-"] = true, ["?"] = true }
function ARIS.ISRVVehicleAdmin.plainPattern(text)
    local parts = {}
    for i = 1, #text do
        local c = text:sub(i, i)
        table.insert(parts, ARIS.ISRVVehicleAdmin.patternMagic[c] and ("%" .. c) or c)
    end
    return table.concat(parts)
end

function ARIS.ISRVVehicleAdmin.overrideState(override)
    if override == nil then return "default" end
    if override == false then return "none" end
    return "set:" .. override
end

function ARIS.ISRVVehicleAdmin.choiceState(choice)
    if choice.action == "set" then return "set:" .. choice.lotClass end
    return choice.action
end

---------------------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------------------

function ARIS.ISRVVehicleAdmin.computeLayout(entries, classes)
    local L = ARIS.ClientUI.getMetrics()      -- font heights, padding, row and control heights
    local small = UIFont.Small

    local column = ARIS.AdminUI.column
    local widestClass = math.max(ARIS.ClientUI.measure(small, getText("IGUI_ARIS_VehAdmin_AllVehicles")), ARIS.ClientUI.measure(small, getText("IGUI_ARIS_VehAdmin_NoInterior")))
    local widestType = ARIS.ClientUI.measure(small, getText("IGUI_ARIS_VehAdmin_None"))
    for _, lotClass in ipairs(classes) do
        widestClass = math.max(widestClass, ARIS.ClientUI.measure(small, lotClass))
        widestType = math.max(widestType, ARIS.ClientUI.measure(small, lotClass))
    end
    L.classColumns = {
        column("IGUI_ARIS_Admin_ColType", widestClass),
        column("IGUI_ARIS_Admin_ColSize", ARIS.ClientUI.measure(small, "10x10")),
        column("IGUI_ARIS_VehAdmin_ColModels", ARIS.ClientUI.measure(small, "0000")),
    }

    -- Vehicle and script names can be long: their columns stop growing at a limit and
    -- cut what doesn't fit
    local widestName, widestScript = 0, 0
    for _, entry in ipairs(entries) do
        widestName = math.max(widestName, ARIS.ClientUI.measure(small, entry.displayName))
        widestScript = math.max(widestScript, ARIS.ClientUI.measure(small, entry.name))
    end
    local widestSource = ARIS.ClientUI.measure(small, "-")
    for _, key in pairs(ARIS.ISRVVehicleAdmin.sourceKeys) do
        widestSource = math.max(widestSource, ARIS.ClientUI.measure(small, getText(key)))
    end
    L.vehicleColumns = {
        column("IGUI_ARIS_VehAdmin_ColVehicle", math.min(widestName, L.fontS * 16), "name"),
        column("IGUI_ARIS_VehAdmin_ColScript", math.min(widestScript, L.fontS * 15), "script"),
        column("IGUI_ARIS_VehAdmin_ColDefault", widestType, "default"),
        column("IGUI_ARIS_VehAdmin_ColRoomType", widestType, "type"),
        column("IGUI_ARIS_VehAdmin_ColSetBy", widestSource, "source"),
    }

    -- The room type chooser: label, combo with the longest choice, Apply
    local widestChoice = math.max(ARIS.ClientUI.measure(small, getText("IGUI_ARIS_VehAdmin_ChoiceNone")),
        ARIS.ClientUI.measure(small, getText("IGUI_ARIS_VehAdmin_ChoiceDefault", "3x10trailer")))
    for _, lotClass in ipairs(classes) do
        if ARIS.lots[lotClass] then
            -- with the longest mark a vehicle can get
            local text = getText("IGUI_ARIS_VehAdmin_ChoiceClass", lotClass, ARIS.AdminUI.getSizeText(lotClass), ARIS.AdminUI.getRoomCount(lotClass),
                string.lower(ARIS.AdminUI.getEntryText(lotClass) or ""))
            for _, mark in pairs(ARIS.ISRVVehicleAdmin.noWayIn) do
                widestChoice = math.max(widestChoice, ARIS.ClientUI.measure(small, getText(mark.choice, text)))
            end
        end
    end
    L.comboW = widestChoice + L.ctrlH + ARIS.AdminUI.textPad * 2
    local chooserW = L.pad + ARIS.ClientUI.measure(small, getText("IGUI_ARIS_VehAdmin_ChangeTo")) + L.pad + L.comboW + L.pad
        + ARIS.ClientUI.buttonWidth(getText("IGUI_ARIS_VehAdmin_Apply")) + L.pad
    local cellsW = 4 * (ARIS.ClientUI.measure(small, getText("IGUI_ARIS_VehAdmin_ValueSetBy", "3x10trailer", getText("IGUI_ARIS_VehAdmin_SourceMap"))) + L.pad * 2)

    -- The selected vehicle's card: name line, the four cells, the chooser and up to two
    -- lines of note on the left; the 3D preview fills its right end
    L.detailsH = L.pad + L.fontM + L.pad + (L.fontS * 2) + L.pad + L.ctrlH + math.floor(L.pad / 2) + L.fontS * 2 + L.pad
    L.previewH = L.detailsH - L.pad * 2
    L.previewW = math.max(150, math.floor(L.previewH * 1.6))

    L.leftW = ARIS.AdminUI.columnsWidth(L.classColumns)
    L.rightW = math.max(ARIS.AdminUI.columnsWidth(L.vehicleColumns), chooserW + L.previewW + L.pad, cellsW + L.previewW + L.pad)

    local screenW, screenH = ARIS.ClientUI.getScreenSize()
    L.width = L.pad + L.leftW + L.pad + L.rightW + L.pad
    if L.width > screenW - 20 then
        L.width = screenW - 20
        L.rightW = L.width - L.pad * 3 - L.leftW
        -- The selected vehicle's card still shows both
        ARIS.AdminUI.dropColumnsToFit(L.vehicleColumns, L.rightW, { "source", "default" })
        -- The preview gets what the chooser leaves; below the size of vanilla's own
        -- vehicle previews it is left out
        L.previewW = math.min(L.previewW, L.rightW - chooserW - L.pad)
        if L.previewW < 150 then L.previewW = 0 end
    end

    -- What the card's left part has once the preview takes its share
    L.contentW = L.previewW > 0 and (L.rightW - L.previewW - L.pad) or L.rightW

    L.summaryH = L.fontS + L.fontM + L.pad
    L.headerH = L.fontM + 2 + L.fontS
    local fixedH = L.titleH + L.pad + L.summaryH + L.pad + L.headerH + L.pad + L.ctrlH + L.pad
        + L.rowH + L.pad + L.detailsH + L.pad
    local listRows = 16
    while listRows > 4 and fixedH + listRows * L.rowH > screenH - 20 do
        listRows = listRows - 1
    end
    L.height = fixedH + listRows * L.rowH
    return L
end

---------------------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------------------

function ARIS.ISRVVehicleAdmin:initialise()
    ISCollapsableWindow.initialise(self)
end

function ARIS.ISRVVehicleAdmin:createChildren()
    ISCollapsableWindow.createChildren(self)
    local L = self.layout

    local top = L.titleH + L.pad
    local bodyTop = top + L.summaryH + L.pad
    local buttonY = top + math.floor((L.summaryH - L.ctrlH) / 2)
    self.btnRefresh = ARIS.AdminUI.addTopButton(self, self.width - L.pad, buttonY, L.ctrlH, "IGUI_ARIS_Admin_Refresh", self.onRefresh, "IGUI_ARIS_Admin_RefreshTooltip")
    self.btnResetAll = ARIS.AdminUI.addTopButton(self, self.btnRefresh.x - L.pad, buttonY, L.ctrlH, "IGUI_ARIS_VehAdmin_ResetAll", self.onResetAll, "IGUI_ARIS_VehAdmin_ResetAllTooltip")
    self.btnResetAll.textColor = { r = ARIS.AdminUI.colors.bad.r, g = ARIS.AdminUI.colors.bad.g, b = ARIS.AdminUI.colors.bad.b, a = 1 }
    self.btnRooms = ARIS.AdminUI.addTopButton(self, self.btnResetAll.x - L.pad, buttonY, L.ctrlH, "IGUI_ARIS_VehAdmin_OpenRoomManager", self.onOpenRoomManager, nil)

    -- Left: room types
    self.leftX = L.pad
    self.leftTitleY = bodyTop
    local classListY = bodyTop + L.fontM + L.pad + L.rowH
    self.classList = ARIS.AdminUI.createList(self, self.leftX, classListY, L.leftW, self.height - L.pad - classListY, L,
        L.classColumns, ARIS.ISRVVehicleAdmin.drawClassRow, self.onClassSelected)
    self:addChild(self.classList)

    -- Right: the vehicles of the selected type
    self.rightX = L.pad + L.leftW + L.pad
    local rightW = L.rightW
    self.headerY = bodyTop
    self.lblInfo = ISLabel:new(self.rightX, bodyTop + L.fontM + 2, L.fontS, "", ARIS.AdminUI.colors.text.r, ARIS.AdminUI.colors.text.g, ARIS.AdminUI.colors.text.b, 1, UIFont.Small, true)
    self.lblInfo:initialise()
    self.lblInfo:instantiate()
    self:addChild(self.lblInfo)
    local filterY = bodyTop + L.headerH + L.pad
    self.filterY = filterY

    self.filterLabelX = self.rightX
    local comboX = self.rightX + ARIS.ClientUI.measure(UIFont.Small, getText("IGUI_ARIS_Admin_Show")) + L.pad
    local filterW = 0
    for _, filter in ipairs(ARIS.ISRVVehicleAdmin.filters) do
        filterW = math.max(filterW, ARIS.ClientUI.measure(UIFont.Small, getText(filter.key)))
    end
    filterW = filterW + L.ctrlH + ARIS.AdminUI.textPad * 2
    self.filterCombo = ISComboBox:new(comboX, filterY, filterW, L.ctrlH, self, self.onFilterChange)
    self.filterCombo:initialise()
    self.filterCombo:instantiate()
    for _, filter in ipairs(ARIS.ISRVVehicleAdmin.filters) do
        self.filterCombo:addOptionWithData(getText(filter.key), filter.data)
    end
    self:addChild(self.filterCombo)

    self.searchLabelX = comboX + filterW + L.pad * 2
    local searchX = self.searchLabelX + ARIS.ClientUI.measure(UIFont.Small, getText("IGUI_ARIS_Admin_Search")) + L.pad
    self.searchBox = ISTextEntryBox:new("", searchX, filterY, math.max(L.ctrlH * 4, self.rightX + rightW - searchX), L.ctrlH)
    self.searchBox.font = UIFont.Small
    self.searchBox:initialise()
    self.searchBox:instantiate()
    self.searchBox:setClearButton(true)
    self.searchBox:setPlaceholderText(getText("IGUI_ARIS_VehAdmin_SearchPlaceholder"))
    self.searchBox.target = self
    self.searchBox.onTextChangeFunction = ARIS.ISRVVehicleAdmin.onSearchChange
    self:addChild(self.searchBox)

    local detailsY = self.height - L.pad - L.detailsH
    local listY = filterY + L.ctrlH + L.pad + L.rowH
    self.vehicleList = ARIS.AdminUI.createList(self, self.rightX, listY, rightW, detailsY - L.pad - listY, L,
        L.vehicleColumns, ARIS.ISRVVehicleAdmin.drawVehicleRow, self.onVehicleSelected)
    self:addChild(self.vehicleList)

    -- The selected vehicle, and where its room type is changed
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

    -- 3D preview of the selected vehicle: drag to turn it, mouse wheel to zoom
    if L.previewW > 0 then
        self:createPreview(rightW - L.pad - L.previewW, L.pad, L.previewW, L.previewH)
    end


    self.chooserY = L.pad + L.fontM + L.pad + L.fontS * 2 + L.pad
    local chooserX = L.pad + ARIS.ClientUI.measure(UIFont.Small, getText("IGUI_ARIS_VehAdmin_ChangeTo")) + L.pad
    self.choiceCombo = ISComboBox:new(chooserX, self.chooserY, L.comboW, L.ctrlH, self, self.onChoiceChange)
    self.choiceCombo:initialise()
    self.choiceCombo:instantiate()
    self.details:addChild(self.choiceCombo)

    self.btnApply = ISButton:new(chooserX + L.comboW + L.pad, self.chooserY, 0, L.ctrlH, getText("IGUI_ARIS_VehAdmin_Apply"), self, self.onApply)
    self.btnApply:initialise()
    self.btnApply:instantiate()
    self.btnApply:setWidthToTitle(ARIS.ClientUI.buttonMinWidth)
    self.details:addChild(self.btnApply)

    self:refreshData(true)
end

-- Rebuilds everything from ARIS.vehiclesData and the overrides. Without force the
-- vehicle list stays where it is (the data changed under it).
function ARIS.ISRVVehicleAdmin:refreshData(force)
    self.version = ARIS.vehiclesDataVersion
    self.entries = ARIS.ISRVVehicleAdmin.collectVehicles()
    self.entryByName = {}
    for _, entry in ipairs(self.entries) do
        self.entryByName[entry.name] = entry
    end

    -- Room types: those a map provides, and those a vehicle uses that no map provides
    local counts = { [ARIS.ISRVVehicleAdmin.allVehicles] = 0, [ARIS.ISRVVehicleAdmin.noInterior] = 0 }
    local problems, withInterior, loaded = 0, 0, 0
    for _, entry in ipairs(self.entries) do
        counts[ARIS.ISRVVehicleAdmin.allVehicles] = counts[ARIS.ISRVVehicleAdmin.allVehicles] + 1
        if entry.current then
            counts[entry.current] = (counts[entry.current] or 0) + 1
        elseif entry.loaded then
            counts[ARIS.ISRVVehicleAdmin.noInterior] = counts[ARIS.ISRVVehicleAdmin.noInterior] + 1
        end
        if entry.problem then problems = problems + 1 end
        if entry.loaded then
            loaded = loaded + 1
            if entry.current then withInterior = withInterior + 1 end
        end
    end
    self.classes = {}
    for _, lotClass in ipairs(ARIS.AdminUI.getSortedClasses()) do
        if ARIS.lots[lotClass] or counts[lotClass] then
            table.insert(self.classes, lotClass)
        end
    end
    local overrides = 0
    for _, _ in pairs(ARIS.vehicleOverrides) do overrides = overrides + 1 end
    self.counts = counts
    self.stats = { loaded = loaded, withInterior = withInterior, overrides = overrides, problems = problems }

    -- A change we sent has come back from the server
    if self.pending and self.pending.version ~= self.version then
        self.pending = nil
        self.failed = false
    end
    -- The vehicle we changed has moved to another room type: follow it there, so it
    -- doesn't vanish from the list
    if self.follow and not self.pending then
        local entry = self.entryByName[self.follow]
        if entry and entry.name == self.selectedVehicle and not self:entryMatches(entry, "all", "") then
            self.selectedClass = entry.current or (entry.loaded and ARIS.ISRVVehicleAdmin.noInterior) or ARIS.ISRVVehicleAdmin.allVehicles
            force = true
        end
        self.follow = nil
    end

    self:populateClasses()
    if force then
        self.classList:ensureVisible(self.classList.selected)
    end
    self:populateVehicles(not force)
    self:updateEditor()
end

function ARIS.ISRVVehicleAdmin:populateClasses()
    local list = self.classList
    list:clear()
    list:addItem(getText("IGUI_ARIS_VehAdmin_AllVehicles"), { lotClass = ARIS.ISRVVehicleAdmin.allVehicles })
    list:addItem(getText("IGUI_ARIS_VehAdmin_NoInterior"), { lotClass = ARIS.ISRVVehicleAdmin.noInterior })
    for _, lotClass in ipairs(self.classes) do
        local item = list:addItem(lotClass, { lotClass = lotClass })
        if not ARIS.lots[lotClass] then
            item.tooltip = getText("IGUI_ARIS_VehAdmin_ProblemUnknownType")
        elseif ARIS.AdminUI.getRoomCount(lotClass) == 0 then
            item.tooltip = getText("IGUI_ARIS_Admin_NoRooms")
        else
            item.tooltip = ARIS.AdminUI.getEntryTooltip(lotClass)
        end
    end
    local found = false
    for i, item in ipairs(list.items) do
        if item.item.lotClass == self.selectedClass then
            list.selected = i
            found = true
        end
    end
    if not found then
        self.selectedClass = ARIS.ISRVVehicleAdmin.allVehicles
        list.selected = 1
    end
end

function ARIS.ISRVVehicleAdmin:entryMatches(entry, filter, search)
    if self.selectedClass == ARIS.ISRVVehicleAdmin.noInterior then
        if entry.current or not entry.loaded then return false end
    elseif self.selectedClass ~= ARIS.ISRVVehicleAdmin.allVehicles then
        if entry.current ~= self.selectedClass then return false end
    end
    if filter == "admin" and entry.override == nil then return false end
    if filter == "default" and entry.override ~= nil then return false end
    if filter == "problems" and not entry.problem then return false end
    if search ~= "" and not string.find(entry.search, search) then return false end
    return true
end

function ARIS.ISRVVehicleAdmin:populateVehicles(keepScroll)
    local list = self.vehicleList
    local yScroll = list:getYScroll()
    list:clear()
    list.selected = 0
    list.smoothScrollTargetY = nil
    list.smoothScrollY = nil

    local filter = self.filterCombo:getOptionData(self.filterCombo.selected) or "all"
    local search = self.searchPattern or ""
    for _, entry in ipairs(self.entries) do
        if self:entryMatches(entry, filter, search) then
            local item = list:addItem(entry.displayName, { name = entry.name })
            if entry.name == self.selectedVehicle then
                list.selected = item.itemindex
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

function ARIS.ISRVVehicleAdmin:getSelectedEntry()
    return self.selectedVehicle and self.entryByName[self.selectedVehicle] or nil
end

-- Fills the room type chooser for the selected vehicle and picks its current setting.
-- Left alone while the setting is unchanged, so a choice not yet applied stays.
function ARIS.ISRVVehicleAdmin:updateEditor()
    local entry = self:getSelectedEntry()
    local state = entry and (entry.name .. "|" .. ARIS.ISRVVehicleAdmin.overrideState(entry.override)) or ""
    if state ~= self.choicesState then
        self.choicesState = state
        self.failed = false
        local combo = self.choiceCombo
        combo:clear()
        if entry then
            local defaultText = entry.defaultClass and getText("IGUI_ARIS_VehAdmin_ChoiceDefault", entry.defaultClass)
                or getText("IGUI_ARIS_VehAdmin_ChoiceDefaultNone")
            combo:addOptionWithData(defaultText, { action = "default" })
            if entry.loaded then
                combo:addOptionWithData(getText("IGUI_ARIS_VehAdmin_ChoiceNone"), { action = "none" })
                for _, lotClass in ipairs(self.classes) do
                    if ARIS.AdminUI.getRoomCount(lotClass) > 0 then
                        local text = ARIS.ISRVVehicleAdmin.choiceText(lotClass, entry.script)
                        combo:addOptionWithData(text, { action = "set", lotClass = lotClass }, ARIS.AdminUI.getEntryTooltip(lotClass))
                    end
                end
            end
            -- An override naming a room type no map provides: shown as it is, can't be applied
            if type(entry.override) == "string" and ARIS.AdminUI.getRoomCount(entry.override) == 0 then
                combo:addOptionWithData(getText("IGUI_ARIS_VehAdmin_ChoiceMissing", entry.override), { action = "keep" })
            end
            local current = ARIS.ISRVVehicleAdmin.overrideState(entry.override)
            combo.selected = 1
            for i, option in ipairs(combo.options) do
                if ARIS.ISRVVehicleAdmin.choiceState(option.data) == current or (option.data.action == "keep") then
                    combo.selected = i
                end
            end
        end
    end
    self:updatePreview()
    self:updateButtons()
end

-- The 3D view in the card, holding one vehicle object that shows whichever is selected
function ARIS.ISRVVehicleAdmin:createPreview(x, y, w, h)
    local L = self.layout
    self.preview = ISUI3DScene:new(x, y, w, h)
    self.preview:initialise()
    self.preview:instantiate()
    self.preview.backgroundColor = { r = 0.12, g = 0.13, b = 0.17, a = 1 }
    self.preview.borderColor = ARIS.AdminUI.colors.panelBorder
    local scene = self.preview.javaObject
    scene:fromLua1("setMaxZoom", 20)
    scene:fromLua1("setDrawGrid", false)
    scene:fromLua1("createVehicle", "vehicle")
    scene:fromLua2("setObjectVisible", "vehicle", false)
    self.preview.render = function(view)
        ISUIElement.render(view)
        local hint = getText("IGUI_ARIS_VehAdmin_PreviewHint")
        view:drawText(ARIS.ClientUI.fitText(UIFont.Small, hint, view.width - 8), 4, view.height - L.fontS - 2, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 0.8, UIFont.Small)
    end
    self.preview:setVisible(false)
    self.previewVehicle = nil
    self.details:addChild(self.preview)
end

-- Puts the selected vehicle in the 3D preview, from the starting view. Vehicles the game
-- hasn't loaded have no model, so the preview hides for them.
function ARIS.ISRVVehicleAdmin:updatePreview()
    if not self.preview then return end
    local entry = self:getSelectedEntry()
    local name = entry and entry.loaded and entry.name or nil
    if name == self.previewVehicle then return end
    self.previewVehicle = name
    local scene = self.preview.javaObject
    if name then
        scene:fromLua2("setVehicleScript", "vehicle", name)
        scene:fromLua2("setObjectVisible", "vehicle", true)
        scene:fromLua1("setZoom", ARIS.ISRVVehicleAdmin.previewZoom)
        scene:fromLua3("setViewRotation", ARIS.ISRVVehicleAdmin.previewRotation[1], ARIS.ISRVVehicleAdmin.previewRotation[2], ARIS.ISRVVehicleAdmin.previewRotation[3])
    else
        scene:fromLua2("setObjectVisible", "vehicle", false)
    end
    self.preview:setVisible(name ~= nil)
end

function ARIS.ISRVVehicleAdmin:getChoice()
    local combo = self.choiceCombo
    if #combo.options == 0 then return nil end
    return combo:getOptionData(combo.selected)
end

function ARIS.ISRVVehicleAdmin:updateButtons()
    local entry = self:getSelectedEntry()
    -- The chooser only shows with a vehicle selected
    local show = entry ~= nil
    if self.choiceCombo:getIsVisible() ~= show then
        self.choiceCombo:setVisible(show)
        self.btnApply:setVisible(show)
    end
    local choice = self:getChoice()
    local canApply = entry ~= nil and choice ~= nil and choice.action ~= "keep" and not self.pending
        and ARIS.ISRVVehicleAdmin.choiceState(choice) ~= ARIS.ISRVVehicleAdmin.overrideState(entry.override)
    self.btnApply:setEnable(canApply)
    self.choiceCombo.disabled = entry == nil or self.pending ~= nil
    self.btnResetAll:setEnable(self.stats.overrides > 0 and not self.pending)
end

-- Shows a vehicle, or a whole room type. With neither, every vehicle.
function ARIS.ISRVVehicleAdmin:selectVehicle(vehicleName, lotClass)
    local entry = vehicleName and self.entryByName[vehicleName]
    if entry then
        self.selectedVehicle = vehicleName
        if entry.current then
            lotClass = entry.current
        elseif entry.loaded then
            lotClass = ARIS.ISRVVehicleAdmin.noInterior
        else
            lotClass = ARIS.ISRVVehicleAdmin.allVehicles
        end
    end
    self.selectedClass = lotClass or ARIS.ISRVVehicleAdmin.allVehicles
    self.filterCombo:selectData("all")
    self:populateClasses()
    self.classList:ensureVisible(self.classList.selected)
    self:populateVehicles(false)
    self:updateEditor()
end

---------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------

-- doDrawItem of the room types list; self is the list
function ARIS.ISRVVehicleAdmin.drawClassRow(list, y, item, alt)
    local h = list.itemheight
    if y + list:getYScroll() + h < 0 or y + list:getYScroll() >= list.height then
        return y + h
    end
    local window = list.adminWindow
    local lotClass = item.item.lotClass
    ARIS.AdminUI.drawRowBackground(list, y, item)

    local color = ARIS.AdminUI.colors.text
    local size = ""
    if lotClass == ARIS.ISRVVehicleAdmin.allVehicles or lotClass == ARIS.ISRVVehicleAdmin.noInterior then
        color = ARIS.AdminUI.colors.accent
    else
        size = ARIS.AdminUI.getSizeText(lotClass)
        if ARIS.AdminUI.getRoomCount(lotClass) == 0 then color = ARIS.AdminUI.colors.bad end
    end
    local count = window.counts[lotClass] or 0
    ARIS.AdminUI.drawCell(list, 1, y, item.text, color, true)
    ARIS.AdminUI.drawCell(list, 2, y, size, ARIS.AdminUI.colors.dim)
    ARIS.AdminUI.drawCell(list, 3, y, tostring(count), count > 0 and ARIS.AdminUI.colors.text or ARIS.AdminUI.colors.dim)
    return y + h
end

-- doDrawItem of the vehicles list
function ARIS.ISRVVehicleAdmin.drawVehicleRow(list, y, item, alt)
    local h = list.itemheight
    if y + list:getYScroll() + h < 0 or y + list:getYScroll() >= list.height then
        return y + h
    end
    local entry = list.adminWindow.entryByName[item.item.name]
    if not entry then return y + h end
    ARIS.AdminUI.drawRowBackground(list, y, item)

    local none = getText("IGUI_ARIS_VehAdmin_None")
    ARIS.AdminUI.drawCell(list, "name", y, entry.displayName, entry.problem and ARIS.AdminUI.colors.bad or ARIS.AdminUI.colors.text, true)
    ARIS.AdminUI.drawCell(list, "script", y, entry.name, ARIS.AdminUI.colors.dim, true)
    ARIS.AdminUI.drawCell(list, "default", y, entry.defaultClass or none, ARIS.AdminUI.colors.dim, true)
    local typeColor = ARIS.AdminUI.colors.text
    if ARIS.ISRVVehicleAdmin.isRoomTypeProblem(entry.problem) then
        typeColor = ARIS.AdminUI.colors.bad
    elseif entry.override ~= nil then
        typeColor = ARIS.AdminUI.colors.accent
    elseif not entry.current then
        typeColor = ARIS.AdminUI.colors.dim
    end
    ARIS.AdminUI.drawCell(list, "type", y, entry.current or none, typeColor, true)
    ARIS.AdminUI.drawCell(list, "source", y, entry.source and getText(ARIS.ISRVVehicleAdmin.sourceKeys[entry.source]) or "-",
        entry.source == "admin" and ARIS.AdminUI.colors.accent or ARIS.AdminUI.colors.dim)
    return y + h
end

function ARIS.ISRVVehicleAdmin:prerender()
    ISCollapsableWindow.prerender(self)
    local L = self.layout
    local top = L.titleH + L.pad

    local tiles = {
        { key = "IGUI_ARIS_VehAdmin_StatModels", value = tostring(self.stats.loaded), color = ARIS.AdminUI.colors.text },
        { key = "IGUI_ARIS_VehAdmin_StatWithInterior", value = tostring(self.stats.withInterior), color = ARIS.AdminUI.colors.free },
        { key = "IGUI_ARIS_VehAdmin_StatOverrides", value = tostring(self.stats.overrides), color = ARIS.AdminUI.colors.accent },
    }
    if self.stats.problems > 0 then
        table.insert(tiles, { key = "IGUI_ARIS_VehAdmin_StatProblems", value = tostring(self.stats.problems), color = ARIS.AdminUI.colors.bad })
    end
    ARIS.AdminUI.drawTiles(self, L.pad, top, tiles, L)

    self:drawText(getText("IGUI_ARIS_Admin_RoomTypes"), self.leftX, self.leftTitleY, ARIS.AdminUI.colors.text.r, ARIS.AdminUI.colors.text.g, ARIS.AdminUI.colors.text.b, 1, UIFont.Medium)

    -- Title and a line about the selected room type
    local title, line, tooltip
    local count = self.counts[self.selectedClass] or 0
    if self.selectedClass == ARIS.ISRVVehicleAdmin.allVehicles then
        title = getText("IGUI_ARIS_VehAdmin_AllVehicles")
        line = getText("IGUI_ARIS_VehAdmin_AllLine", self.stats.loaded, self.stats.withInterior)
    elseif self.selectedClass == ARIS.ISRVVehicleAdmin.noInterior then
        title = getText("IGUI_ARIS_VehAdmin_NoInterior")
        line = getText("IGUI_ARIS_VehAdmin_NoInteriorLine")
    else
        title = self.selectedClass
        if not ARIS.lots[self.selectedClass] then
            line = getText("IGUI_ARIS_VehAdmin_ProblemUnknownType")
        elseif ARIS.AdminUI.getRoomCount(self.selectedClass) == 0 then
            line = getText("IGUI_ARIS_Admin_NoRooms")
        else
            line = getText("IGUI_ARIS_VehAdmin_ClassLine", ARIS.AdminUI.getSizeText(self.selectedClass), ARIS.AdminUI.getRoomCount(self.selectedClass),
                ARIS.AdminUI.getEntryText(self.selectedClass), count)
            tooltip = ARIS.AdminUI.getEntryTooltip(self.selectedClass)
        end
    end
    self:drawText(title, self.rightX, self.headerY, ARIS.AdminUI.colors.accent.r, ARIS.AdminUI.colors.accent.g, ARIS.AdminUI.colors.accent.b, 1, UIFont.Medium)
    self.lblInfo:setName(ARIS.ClientUI.fitText(UIFont.Small, line, L.rightW))
    self.lblInfo:setTooltip(tooltip)

    local labelY = self.filterY + (L.ctrlH - L.fontS) / 2
    self:drawText(getText("IGUI_ARIS_Admin_Show"), self.filterLabelX, labelY, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
    self:drawText(getText("IGUI_ARIS_Admin_Search"), self.searchLabelX, labelY, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
end

function ARIS.ISRVVehicleAdmin:render()
    ISCollapsableWindow.render(self)
    if #self.vehicleList.items == 0 then
        self:drawTextCentre(getText("IGUI_ARIS_VehAdmin_NoMatch"), self.vehicleList.x + self.vehicleList.width / 2,
            self.vehicleList.y + self.layout.rowH, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
    end
end

-- The selected vehicle: name, its default and current room type, the chooser and a note
-- on what the chosen change does
function ARIS.ISRVVehicleAdmin:drawDetails(panel)
    local L = self.layout
    local entry = self:getSelectedEntry()
    if not entry then
        panel:drawTextCentre(getText("IGUI_ARIS_VehAdmin_SelectVehicle"), panel.width / 2, (panel.height - L.fontS) / 2,
            ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
        return
    end

    -- Text keeps to the left of the 3D preview
    local contentW = L.contentW
    panel:drawText(ARIS.ClientUI.fitText(UIFont.Medium, entry.displayName, contentW / 2), L.pad, L.pad, ARIS.AdminUI.colors.text.r, ARIS.AdminUI.colors.text.g, ARIS.AdminUI.colors.text.b, 1, UIFont.Medium)
    local nameW = ARIS.ClientUI.measure(UIFont.Medium, ARIS.ClientUI.fitText(UIFont.Medium, entry.displayName, contentW / 2))
    local scriptX = L.pad + nameW + L.pad * 2
    local scriptY = L.pad + (L.fontM - L.fontS) / 2
    -- Script name, then the problem if there is one, sharing what's left of the line
    local room = contentW - scriptX - L.pad
    local scriptText = ARIS.ClientUI.fitText(UIFont.Small, entry.name, entry.problem and math.floor(room / 2) or room)
    panel:drawText(scriptText, scriptX, scriptY, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
    if entry.problem then
        local problemX = scriptX + ARIS.ClientUI.measure(UIFont.Small, scriptText) + L.pad * 2
        panel:drawText(ARIS.ClientUI.fitText(UIFont.Small, getText(ARIS.ISRVVehicleAdmin.problemKeys[entry.problem]), contentW - problemX - L.pad), problemX, scriptY,
            ARIS.AdminUI.colors.bad.r, ARIS.AdminUI.colors.bad.g, ARIS.AdminUI.colors.bad.b, 1, UIFont.Small)
    end

    local none = getText("IGUI_ARIS_VehAdmin_None")
    local defaultValue = entry.defaultClass
        and getText("IGUI_ARIS_VehAdmin_ValueSetBy", entry.defaultClass, getText(ARIS.ISRVVehicleAdmin.sourceKeys[entry.defaultSource])) or none
    local currentValue = entry.current
        and getText("IGUI_ARIS_VehAdmin_ValueSetBy", entry.current, getText(ARIS.ISRVVehicleAdmin.sourceKeys[entry.source])) or none
    local roomsValue, entryValue = "-", "-"
    if entry.current then
        local rooms = ARIS.AdminUI.getRoomCount(entry.current)
        roomsValue = rooms > 0 and getText("IGUI_ARIS_VehAdmin_ValueRooms", rooms, ARIS.AdminUI.getSizeText(entry.current)) or getText("IGUI_ARIS_VehAdmin_None")
        entryValue = ARIS.AdminUI.getEntryText(entry.current) or "-"
    end
    local noWayIn = ARIS.ISRVVehicleAdmin.noWayIn[entry.problem] ~= nil
    local cells = {
        { "IGUI_ARIS_VehAdmin_Default", defaultValue, ARIS.AdminUI.colors.text },
        { "IGUI_ARIS_VehAdmin_Current", currentValue, ARIS.ISRVVehicleAdmin.isRoomTypeProblem(entry.problem) and ARIS.AdminUI.colors.bad
            or (entry.override ~= nil and ARIS.AdminUI.colors.accent) or ARIS.AdminUI.colors.text },
        { "IGUI_ARIS_VehAdmin_EnteredFrom", entryValue, noWayIn and ARIS.AdminUI.colors.bad or ARIS.AdminUI.colors.text },
        { "IGUI_ARIS_VehAdmin_Rooms", roomsValue, ARIS.AdminUI.colors.text },
    }
    local cellW = math.floor((contentW - L.pad * 2) / #cells)
    local cellY = L.pad + L.fontM + L.pad
    for i, cell in ipairs(cells) do
        local cx = L.pad + (i - 1) * cellW
        panel:drawText(getText(cell[1]), cx, cellY, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)
        panel:drawText(ARIS.ClientUI.fitText(UIFont.Small, cell[2], cellW - L.pad), cx, cellY + L.fontS, cell[3].r, cell[3].g, cell[3].b, 1, UIFont.Small)
    end

    panel:drawText(getText("IGUI_ARIS_VehAdmin_ChangeTo"), L.pad, self.chooserY + (L.ctrlH - L.fontS) / 2, ARIS.AdminUI.colors.dim.r, ARIS.AdminUI.colors.dim.g, ARIS.AdminUI.colors.dim.b, 1, UIFont.Small)

    -- What the chosen change does
    local note, noteColor = nil, ARIS.AdminUI.colors.dim
    local choice = self:getChoice()
    if self.pending then
        note, noteColor = getText("IGUI_ARIS_VehAdmin_Saving"), ARIS.AdminUI.colors.accent
    elseif self.failed then
        note, noteColor = getText("IGUI_ARIS_VehAdmin_NotConfirmed"), ARIS.AdminUI.colors.bad
    elseif not entry.loaded then
        note = getText("IGUI_ARIS_VehAdmin_NoteNotLoaded")
    elseif choice and ARIS.ISRVVehicleAdmin.choiceState(choice) ~= ARIS.ISRVVehicleAdmin.overrideState(entry.override) then
        -- The room type the vehicle would get
        local target = choice.lotClass
        if choice.action == "default" then target = entry.defaultClass end
        if choice.action == "none" then target = nil end
        local canEnter, why = true, nil
        if target then canEnter, why = ARIS.AdminUI.canEnterWith(entry.script, target) end
        if not target then
            note = getText("IGUI_ARIS_VehAdmin_NoteNone")
        elseif not canEnter then
            -- Trailer types take dozens of parts: name a few, the type's tooltip has them all
            note = getText(ARIS.ISRVVehicleAdmin.noWayIn[why].note, target, ARIS.AdminUI.getEntryPartsText(target))
            noteColor = ARIS.AdminUI.colors.bad
        else
            note = getText("IGUI_ARIS_VehAdmin_NoteKeepRoom")
        end
    end
    if note then
        local noteY = self.chooserY + L.ctrlH + math.floor(L.pad / 2)
        for i, line in ipairs(ARIS.ClientUI.wrapText(UIFont.Small, note, contentW - L.pad * 2, 2)) do
            panel:drawText(line, L.pad, noteY + (i - 1) * L.fontS, noteColor.r, noteColor.g, noteColor.b, 1, UIFont.Small)
        end
    end
end

---------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------

function ARIS.ISRVVehicleAdmin:update()
    ISCollapsableWindow.update(self)
    if self.version ~= ARIS.vehiclesDataVersion then
        self:refreshData(false)
    end
    if self.pending and getTimestampMs() - self.pending.since > ARIS.ISRVVehicleAdmin.pendingTimeoutMs then
        self.pending = nil
        self.follow = nil
        self.failed = true
        self:updateButtons()
    end
end

function ARIS.ISRVVehicleAdmin:onClassSelected(data)
    if not data or data.lotClass == self.selectedClass then return end
    self.selectedClass = data.lotClass
    local entry = self:getSelectedEntry()
    if entry and not self:entryMatches(entry, "all", "") then
        self.selectedVehicle = nil
    end
    self:populateVehicles(false)
    self:updateEditor()
end

function ARIS.ISRVVehicleAdmin:onVehicleSelected(data)
    if not data then return end
    self.selectedVehicle = data.name
    self:updateEditor()
end

function ARIS.ISRVVehicleAdmin:onFilterChange()
    self:populateVehicles(false)
end

function ARIS.ISRVVehicleAdmin:onChoiceChange()
    self.failed = false
    self:updateButtons()
end

-- onTextChangeFunction of the search box; self is the window
function ARIS.ISRVVehicleAdmin:onSearchChange()
    local text = string.lower(self.searchBox:getInternalText() or "")
    local pattern = ARIS.ISRVVehicleAdmin.plainPattern(text)
    if pattern ~= self.searchPattern then
        self.searchPattern = pattern
        self:populateVehicles(false)
    end
end

-- Sends a change: to the server in multiplayer (which sends the result back to every
-- player), straight to the server code in single player
function ARIS.ISRVVehicleAdmin:sendCommand(command, args)
    local playerObj = getSpecificPlayer(self.playerNum)
    if isClient() then
        sendClientCommand(playerObj, "ARIS", command, args)
        self.pending = { since = getTimestampMs(), version = ARIS.vehiclesDataVersion }
    else
        ARIS[command](playerObj, args)
    end
    self:updateButtons()
end

function ARIS.ISRVVehicleAdmin:onApply()
    local entry = self:getSelectedEntry()
    local choice = self:getChoice()
    if not entry or not choice or choice.action == "keep" then return end
    self.follow = entry.name
    self:sendCommand("setVehicleOverride", { vehicle = entry.name, action = choice.action, lotClass = choice.lotClass })
end

function ARIS.ISRVVehicleAdmin:onResetAll()
    if self.stats.overrides == 0 then return end
    ARIS.AdminUI.confirm(self.playerNum, getText("IGUI_ARIS_VehAdmin_ConfirmResetAll", self.stats.overrides), self, function(window)
        window:sendCommand("resetVehicleOverrides", {})
    end)
end

function ARIS.ISRVVehicleAdmin:onRefresh()
    if ARIS.ClientForceSync then
        ARIS.ClientForceSync()
    end
    self:refreshData(false)
end

function ARIS.ISRVVehicleAdmin:onOpenRoomManager()
    local lotClass = (self.selectedClass ~= ARIS.ISRVVehicleAdmin.allVehicles and self.selectedClass ~= ARIS.ISRVVehicleAdmin.noInterior) and self.selectedClass or nil
    ARIS.openRVInteriorAdmin(self.playerNum, nil, lotClass)
end

function ARIS.ISRVVehicleAdmin:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if ARIS.vehicleManager_instance == self then
        ARIS.vehicleManager_instance = nil
    end
end

function ARIS.ISRVVehicleAdmin:new(x, y, playerNum, entries, layout)
    local o = ISCollapsableWindow:new(x, y, layout.width, layout.height)
    setmetatable(o, self)
    self.__index = self
    o.playerNum = playerNum
    o.layout = layout
    o.entries = entries
    o.entryByName = {}
    o.counts = {}
    o.classes = {}
    o.stats = { loaded = 0, withInterior = 0, overrides = 0, problems = 0 }
    o.selectedClass = ARIS.ISRVVehicleAdmin.allVehicles
    o.selectedVehicle = nil
    o.searchPattern = ""
    o.pending = nil
    o.follow = nil
    o.failed = false
    o.title = getText("IGUI_ARIS_VehAdmin_Title")
    o.backgroundColor = {r = 0.08, g = 0.08, b = 0.11, a = 0.96}
    o.borderColor = {r = 0.4, g = 0.4, b = 0.4, a = 1}
    o.moveWithMouse = true
    o.pin = true
    o:setResizable(false)
    o:setDrawFrame(true)
    return o
end

-- Opens the window. vehicleName selects that vehicle; lotClass alone selects that room
-- type; with neither, it lists every vehicle.
function ARIS.openRVVehicleAdmin(playerNum, vehicleName, lotClass)
    local playerObj = getSpecificPlayer(playerNum)
    if not ARIS.AdminUI.canOpen(playerObj) then return end
    if ARIS.vehicleManager_instance then
        ARIS.vehicleManager_instance:close()
    end
    local entries = ARIS.ISRVVehicleAdmin.collectVehicles()
    local layout = ARIS.ISRVVehicleAdmin.computeLayout(entries, ARIS.AdminUI.getSortedClasses())
    local x, y = ARIS.ClientUI.centerOnScreen(layout.width, layout.height)
    local ui = ARIS.ISRVVehicleAdmin:new(x, y, playerNum, entries, layout)
    ui:initialise()
    ui:addToUIManager()
    ui:selectVehicle(vehicleName, lotClass)
    ARIS.vehicleManager_instance = ui
    return ui
end
