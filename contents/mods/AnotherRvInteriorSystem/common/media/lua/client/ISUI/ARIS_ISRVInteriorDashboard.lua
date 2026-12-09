-- Credit
-- https://steamcommunity.com/sharedfiles/filedetails/?id=3683545014

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ARIS_Client_UI_Utilities"

ARIS.ISRVInteriorDashboard = ISPanel:derive("ARIS.ISRVInteriorDashboard")
ARIS.ISRVInteriorDashboard.instance = nil

-- Sizes at the smallest font size; ARIS.ClientUI.scale grows them with the fonts
ARIS.ISRVInteriorDashboard.baseWidth = 360       -- the narrowest the dashboard gets
ARIS.ISRVInteriorDashboard.baseHeight = 300      -- until its rows set the real height
ARIS.ISRVInteriorDashboard.minBarWidth = 110     -- shortest a fuel, condition or water bar gets

function ARIS.ISRVInteriorDashboard:initialise()
    local lotID = ARIS.getPlayerAtWhichLot(self.character)
    local lotClass, lotIndex = ARIS.getLotClassID(lotID)

    if not lotClass or not lotIndex then
        self:onClose()
        self.character:setHaloNote(getText("IGUI_ARIS_No_Lot_Found"), 250, 250, 250, 300)
        return false
    end
    local lot = ARIS.lots[lotClass]
    local room = lot.rooms[lotIndex]
    local z = room.sz + lot.genFloor

    for x = room.sx, room.ex do
        for y = room.sy, room.ey do
            local square = getSquare(x, y, z)
            if square then
                if square:getGenerator() then
                    self.generatorObj = square:getGenerator()
                end

                local objects = square:getObjects()
                for i = 0, objects:size() - 1 do
                    local object = objects:get(i)
                    if object and object:getFluidContainer() and not instanceof(object, "IsoGenerator") then
                        table.insert(self.waterObj, object)
                    end
                end
            end
        end
    end
    self.curSquare = self.character:getSquare()
    ISPanel.initialise(self)
end

-- Sizes of the dashboard, measured from the fonts and this room's barrels. The label column
-- fits the longest label, and the window is as wide as its widest row needs: never
-- narrower than baseWidth, never wider than the screen.
function ARIS.ISRVInteriorDashboard:computeLayout()
    local UI = ARIS.ClientUI
    local L = {}
    L.pad = math.max(2, UI.scale(5))
    L.hS = UI.getFontHeight(UIFont.NewSmall)
    L.hM = UI.getFontHeight(UIFont.NewMedium)
    L.hL = UI.getFontHeight(UIFont.NewLarge)
    L.closeSize = math.max(UI.scale(22), UI.getFontHeight(UIFont.Small) + 4)

    -- Labels in front of the bars
    local labels = {
        getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorStatus"),
        getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorFuel"),
        getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorCondition"),
    }
    for i = 1, #self.waterObj do
        table.insert(labels, getText("IGUI_ARIS_ISRVInteriorDashboard_Barrel", i))
    end
    L.barX = L.pad * 4 + UI.measureWidest(UIFont.NewSmall, labels) + L.pad * 2
    L.amountW = math.max(UI.measure(UIFont.NewSmall, "100%"), L.pad * 6)
    local minBar = UI.scale(ARIS.ISRVInteriorDashboard.minBarWidth)

    -- The generator's buttons: Connect alone, or Turn On/Off, Refuel and Fix side by side
    local actions = {}
    for _, key in ipairs({ "btnToggleOn", "btnToggleOff", "btnRefuel", "btnRefuelCancel", "btnFix", "btnFixCancel" }) do
        table.insert(actions, getText("IGUI_ARIS_ISRVInteriorDashboard_" .. key))
    end
    L.connectW = UI.measure(UIFont.NewMedium, getText("IGUI_ARIS_ISRVInteriorDashboard_btnConnect")) + L.pad * 6
    L.actionW = UI.measureWidest(UIFont.NewMedium, actions) + L.pad * 2

    -- A barrel's row: bar, capacity, Move Barrel and Fill Water
    L.rowH = math.max(L.hS, UI.getFontHeight(UIFont.Small) + L.pad)
    L.fillW = UI.measure(UIFont.Small, getText("IGUI_ARIS_ISRVInteriorDashboard_btnAddWater")) + L.pad * 4
    L.capW = UI.measure(UIFont.NewSmall, "00000L")

    local width = UI.scale(ARIS.ISRVInteriorDashboard.baseWidth)
    local need = {
        L.pad * 3 + UI.measure(UIFont.NewLarge, getText("IGUI_ARIS_ISRVInteriorDashboard_Dashboard")) + L.pad * 4 + L.closeSize + L.pad * 2,
        L.pad * 3 + UI.measureWidest(UIFont.NewMedium, { getText("IGUI_ARIS_ISRVInteriorDashboard_Generator"),
            getText("IGUI_ARIS_ISRVInteriorDashboard_WaterStorage") }) + L.pad * 3,
        L.barX + UI.measureWidest(UIFont.NewSmall, { getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorStatusOn"),
            getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorStatusOff") }) + L.pad * 3,
        L.barX + minBar + L.pad + L.amountW + L.pad * 2,
        L.pad * 3 + L.connectW + L.pad * 3,
        L.pad * 3 + L.actionW * 3 + L.pad * 2 * 2 + L.pad * 3,
    }
    if #self.waterObj > 0 then
        table.insert(need, L.barX + minBar + L.pad + L.capW + L.pad + L.rowH + L.pad + L.fillW + L.pad * 3)
    else
        table.insert(need, L.pad * 4 + UI.measure(UIFont.NewSmall, getText("IGUI_ARIS_ISRVInteriorDashboard_NoWaterStorage")) + L.pad * 3)
    end
    for _, w in ipairs(need) do
        width = math.max(width, w)
    end
    local screenW = UI.getScreenSize()
    L.width = math.min(math.ceil(width), screenW - 20)
    L.amountX = L.width - L.pad * 2 - L.amountW
    return L
end

function ARIS.ISRVInteriorDashboard:createChildren()
    -- Every size comes from the fonts (ARIS.ClientUI): see computeLayout
    local L = self:computeLayout()
    self.layout = L
    self:setWidth(L.width)
    local padGeneral = L.pad
    local barX = L.barX
    local qtyX = L.amountX
    local barWidth = qtyX - padGeneral - barX
    local x, y
    local btnHeight, btnWidth

    self.lblDashboard = ISLabel:new(padGeneral * 3, padGeneral * 2, L.hL, getText("IGUI_ARIS_ISRVInteriorDashboard_Dashboard"), 0.85, 0.92, 1, 1, UIFont.NewLarge, true)
    self.lblDashboard:initialise()
    self.lblDashboard:instantiate()
    self:addChild(self.lblDashboard)

    local btnCloseSize = L.closeSize
    self.closeBtn = ISButton:new(self.width - btnCloseSize - padGeneral * 2, padGeneral * 2, btnCloseSize, btnCloseSize, "X", self, ARIS.ISRVInteriorDashboard.onClose)
    self.closeBtn:initialise()
    self.closeBtn:instantiate()
    self.closeBtn.borderColor = {r = 0.6, g = 0.3, b = 0.3, a = 0.8}
    self.closeBtn.backgroundColor = {r = 0.35, g = 0.12, b = 0.12, a = 0.9}
    self.closeBtn.textColor = {r = 1, g = 0.8, b = 0.8, a = 1}
    self:addChild(self.closeBtn)

    y = self.closeBtn.y + self.closeBtn.height + padGeneral * 4

    self.lblGenerator = ISLabel:new(padGeneral * 3, y, L.hM, getText("IGUI_ARIS_ISRVInteriorDashboard_Generator"), 0.85, 0.92, 1, 1, UIFont.NewMedium, true)
    self.lblGenerator:initialise()
    self.lblGenerator:instantiate()
    self:addChild(self.lblGenerator)

    y = self.lblGenerator.y + self.lblGenerator.height + padGeneral

    self.lblGeneratorStatus = ISLabel:new(padGeneral * 4, y, L.hS, getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorStatus"), 0.6, 0.6, 0.65, 1, UIFont.NewSmall, true)
    self.lblGeneratorStatus:initialise()
    self.lblGeneratorStatus:instantiate()
    self:addChild(self.lblGeneratorStatus)

    self.lblGeneratorStatusToggle = ISLabel:new(barX, y, L.hS, "NIL", 0.6, 0.6, 0.65, 1, UIFont.NewSmall, true)
    self.lblGeneratorStatusToggle:initialise()
    self.lblGeneratorStatusToggle:instantiate()
    self:addChild(self.lblGeneratorStatusToggle)

    y = self.lblGeneratorStatusToggle.y + self.lblGeneratorStatusToggle.height + padGeneral

    self.lblGeneratorFuel = ISLabel:new(padGeneral * 4, y, L.hS, getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorFuel"), 0.6, 0.6, 0.65, 1, UIFont.NewSmall, true)
    self.lblGeneratorFuel:initialise()
    self.lblGeneratorFuel:instantiate()
    self:addChild(self.lblGeneratorFuel)

    self.barFuel = ISProgressBar:new(barX, y, barWidth, self.lblGeneratorFuel.height, nil, nil)
    self.barFuel:initialise()
    self.barFuel:instantiate()
    self:addChild(self.barFuel)
    self.barFuel:setProgress(0.5)
    self.barFuel.progressColor = {r=0.22, g=0.45, b=0.9, a=0.9}
    self.barFuel.borderColor = {r=0.22, g=0.45, b=0.9, a=0.9}
    self.barFuel.backgroundColor = {r=0.1, g=0.1, b=0.1, a=0.9}

    self.lblGeneratorFuelAmount = ISLabel:new(barX + self.barFuel.width + padGeneral, y, L.hS, "NIL", 0.6, 0.6, 0.65, 1, UIFont.NewSmall, true)
    self.lblGeneratorFuelAmount:initialise()
    self.lblGeneratorFuelAmount:instantiate()
    self:addChild(self.lblGeneratorFuelAmount)

    y = self.lblGeneratorFuel.y + self.lblGeneratorFuel.height + padGeneral

    self.lblGeneratorCondition = ISLabel:new(padGeneral * 4, y, L.hS, getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorCondition"), 0.6, 0.6, 0.65, 1, UIFont.NewSmall, true)
    self.lblGeneratorCondition:initialise()
    self.lblGeneratorCondition:instantiate()
    self:addChild(self.lblGeneratorCondition)

    self.barCondition = ISProgressBar:new(barX, y, barWidth, self.lblGeneratorFuel.height, nil, nil)
    self.barCondition:initialise()
    self.barCondition:instantiate()
    self:addChild(self.barCondition)
    self.barCondition:setProgress(0.5)
    self.barCondition.progressColor = {r=0.22, g=0.45, b=0.9, a=0.9}
    self.barCondition.borderColor = {r=0.22, g=0.45, b=0.9, a=0.9}
    self.barCondition.backgroundColor = {r=0.1, g=0.1, b=0.1, a=0.9}

    self.lblGeneratorConditionAmount = ISLabel:new(barX + self.barCondition.width + padGeneral, y, L.hS, "NIL", 0.6, 0.6, 0.65, 1, UIFont.NewSmall, true)
    self.lblGeneratorConditionAmount:initialise()
    self.lblGeneratorConditionAmount:instantiate()
    self:addChild(self.lblGeneratorConditionAmount)

    y = self.lblGeneratorCondition.y + self.lblGeneratorCondition.height + padGeneral * 2

    btnHeight = L.hM + padGeneral
    btnWidth = ARIS.ClientUI.measure(UIFont.NewMedium, getText("IGUI_ARIS_ISRVInteriorDashboard_btnConnect"))
    self.connectBtn = ISButton:new(padGeneral * 3, y, btnWidth + padGeneral * 6, btnHeight, getText("IGUI_ARIS_ISRVInteriorDashboard_btnConnect"), self, self.onConnect)
    self.connectBtn:initialise()
    self.connectBtn:instantiate()
    self.connectBtn.backgroundColor = {r = 0.35, g = 0.28, b = 0.08, a = 0.9}
    self.connectBtn.borderColor = {r = 0.6, g = 0.5, b = 0.2, a = 0.8}
    self.connectBtn:setVisible(false)
    self:addChild(self.connectBtn)

    local json = {
        "IGUI_ARIS_ISRVInteriorDashboard_btnToggleOn",
        "IGUI_ARIS_ISRVInteriorDashboard_btnToggleOff",
        "IGUI_ARIS_ISRVInteriorDashboard_btnRefuel",
        "IGUI_ARIS_ISRVInteriorDashboard_btnRefuelCancel",
        "IGUI_ARIS_ISRVInteriorDashboard_btnFix",
        "IGUI_ARIS_ISRVInteriorDashboard_btnFixCancel",
    }

    btnWidth = 0
    for _, key in ipairs(json) do
        local tempX = ARIS.ClientUI.measure(UIFont.NewMedium, getText(key))
        if tempX > btnWidth then
            btnWidth = tempX
        end
    end

    btnWidth = btnWidth + padGeneral * 2
    self.btnGeneratorToggle = ISButton:new(padGeneral * 3, y, btnWidth, btnHeight, "Toggle", self, self.onToggle)
    self.btnGeneratorToggle:initialise()
    self.btnGeneratorToggle:instantiate()
    self.btnGeneratorToggle:setVisible(false)
    self:addChild(self.btnGeneratorToggle)

    x = self.btnGeneratorToggle.x + self.btnGeneratorToggle.width + padGeneral * 2
    self.btnRefuel = ISButton:new(x, y, btnWidth, btnHeight, getText("IGUI_ARIS_ISRVInteriorDashboard_btnRefuel"), self, self.onRefuel)
    self.btnRefuel:initialise()
    self.btnRefuel:instantiate()
    self.btnRefuel:setVisible(false)
    self:addChild(self.btnRefuel)

    x = self.btnRefuel.x + self.btnRefuel.width + padGeneral * 2
    self.btnFix = ISButton:new(x, y, btnWidth, btnHeight, getText("IGUI_ARIS_ISRVInteriorDashboard_btnFix"), self, self.onFix)
    self.btnFix:initialise()
    self.btnFix:instantiate()
    self.btnFix.backgroundColor = {r = 0.35, g = 0.28, b = 0.08, a = 0.9}
    self.btnFix.borderColor = {r = 0.6, g = 0.5, b = 0.2, a = 0.8}
    self.btnFix:setVisible(false)
    self:addChild(self.btnFix)

    y = self.btnRefuel.y + self.btnRefuel.height + padGeneral * 4

    self.lblWaterStorage = ISLabel:new(padGeneral * 3, y, L.hM, getText("IGUI_ARIS_ISRVInteriorDashboard_WaterStorage"), 0.85, 0.92, 1, 1, UIFont.NewMedium, true)
    self.lblWaterStorage:initialise()
    self.lblWaterStorage:instantiate()
    self:addChild(self.lblWaterStorage)

    y = self.lblWaterStorage.y + self.lblWaterStorage.height + padGeneral

    -- One row per barrel: name, its own level bar (amount inside), capacity, a Move Barrel image button
    -- and its own Fill Water button
    local fillText = getText("IGUI_ARIS_ISRVInteriorDashboard_btnAddWater")
    local fillWidth = ARIS.ClientUI.measure(UIFont.Small, fillText) + padGeneral * 4
    local rowHeight = math.max(self.lblGeneratorFuel.height, ARIS.ClientUI.getFontHeight(UIFont.Small) + padGeneral)
    local fillX = self.width - padGeneral * 3 - fillWidth
    local capWidth = ARIS.ClientUI.measure(UIFont.NewSmall, "00000L")
    local moveX = fillX - padGeneral - rowHeight
    local capX = moveX - padGeneral - capWidth
    local moveIcon = getTexture("media/ui/Furniture_Place.png")
    local waterBarWidth = capX - padGeneral - barX

    self.waterRows = {}
    for i, object in ipairs(self.waterObj) do
        local row = { object = object }

        row.lblName = ISLabel:new(padGeneral * 4, y, rowHeight, getText("IGUI_ARIS_ISRVInteriorDashboard_Barrel", i), 0.6, 0.6, 0.65, 1, UIFont.NewSmall, true)
        row.lblName:initialise()
        row.lblName:instantiate()
        self:addChild(row.lblName)

        row.bar = ISProgressBar:new(barX, y, waterBarWidth, rowHeight, nil, nil)
        row.bar:initialise()
        row.bar:instantiate()
        self:addChild(row.bar)
        row.bar:setProgress(0)
        row.bar.progressColor = {r=0.22, g=0.45, b=0.9, a=0.9}
        row.bar.borderColor = {r=0.22, g=0.45, b=0.9, a=0.9}
        row.bar.backgroundColor = {r=0.1, g=0.1, b=0.1, a=0.9}

        row.lblMax = ISLabel:new(capX, y, rowHeight, "NIL", 0.6, 0.6, 0.65, 1, UIFont.NewSmall, true)
        row.lblMax:initialise()
        row.lblMax:instantiate()
        self:addChild(row.lblMax)

        row.btnMove = ISButton:new(moveX, y, rowHeight, rowHeight, "", self, self.onMoveBarrel)
        row.btnMove:initialise()
        row.btnMove:instantiate()
        row.btnMove.arisBarrel = object
        row.btnMove:setImage(moveIcon)
        row.btnMove:forceImageSize(rowHeight - 4, rowHeight - 4)
        row.btnMove:setTooltip(getText("IGUI_ARIS_ISRVInteriorDashboard_btnMoveBarrel"))
        row.btnMove.backgroundColor = {r = 0.12, g = 0.2, b = 0.3, a = 0.9}
        row.btnMove.borderColor = {r = 0.3, g = 0.45, b = 0.6, a = 0.8}
        row.btnMove:setVisible(false)
        self:addChild(row.btnMove)

        row.btn = ISButton:new(fillX, y, fillWidth, rowHeight, fillText, self, self.onAddWater)
        row.btn:initialise()
        row.btn:instantiate()
        row.btn.arisBarrel = object
        row.btn.backgroundColor = {r = 0.35, g = 0.28, b = 0.08, a = 0.9}
        row.btn.borderColor = {r = 0.6, g = 0.5, b = 0.2, a = 0.8}
        row.btn:setVisible(false)
        self:addChild(row.btn)

        table.insert(self.waterRows, row)
        y = y + rowHeight + padGeneral
    end

    if #self.waterRows == 0 then
        self.lblNoWater = ISLabel:new(padGeneral * 4, y, L.hS, getText("IGUI_ARIS_ISRVInteriorDashboard_NoWaterStorage"), 0.6, 0.6, 0.65, 1, UIFont.NewSmall, true)
        self.lblNoWater:initialise()
        self.lblNoWater:instantiate()
        self:addChild(self.lblNoWater)
        y = y + self.lblNoWater.height + padGeneral
    end

    self:setHeight(y + padGeneral)
    -- Centred where it was opened, and all of it on the screen
    local px, py = ARIS.ClientUI.clampToScreen(math.floor(self.centerX - self.width / 2),
        math.floor(self.centerY - self.height / 2), self.width, self.height)
    self:setX(px)
    self:setY(py)
    self:refreshData()
end

function ARIS.ISRVInteriorDashboard:refreshData()
    self.lblGeneratorStatusToggle:setName("NIL")
    self.barFuel:setProgress(0)
    self.lblGeneratorFuelAmount:setName("NIL")
    self.barCondition:setProgress(0)
    self.lblGeneratorConditionAmount:setName("NIL")
    self.connectBtn:setVisible(false)
    self.btnGeneratorToggle:setVisible(false)
    self.btnRefuel:setVisible(false)
    self.btnFix:setVisible(false)

    if self.generatorObj and self.generatorObj:getObjectIndex() ~= -1 then
        local fuelPercentage = self.generatorObj:getFuelPercentage()
        local generatorCondition = self.generatorObj:getCondition()
        self.barFuel:setProgress(fuelPercentage / 100)
        self.lblGeneratorFuelAmount:setName(tostring(math.floor(fuelPercentage)) .. "%")
        self.barCondition:setProgress(generatorCondition / 100)
        self.lblGeneratorConditionAmount:setName(tostring(math.floor(generatorCondition)) .. "%")

        if self.generatorObj:isActivated() then
            self.lblGeneratorStatusToggle:setName(getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorStatusOn"))
            self.lblGeneratorStatusToggle:setColor(0.3, 0.92, 0.3)
            self.btnGeneratorToggle.backgroundColor = {r = 0.35, g = 0.12, b = 0.12, a = 0.9}
            self.btnGeneratorToggle.borderColor = {r = 0.6, g = 0.3, b = 0.3, a = 0.8}
            self.btnGeneratorToggle:setTitle(getText("IGUI_ARIS_ISRVInteriorDashboard_btnToggleOff"))
        else
            self.lblGeneratorStatusToggle:setName(getText("IGUI_ARIS_ISRVInteriorDashboard_GeneratorStatusOff"))
            self.lblGeneratorStatusToggle:setColor(0.75, 0.3, 0.3)
            self.btnGeneratorToggle:setTitle(getText("IGUI_ARIS_ISRVInteriorDashboard_btnToggleOn"))
            self.btnGeneratorToggle.backgroundColor = {r = 0.12, g = 0.25, b = 0.12, a = 0.9}
            self.btnGeneratorToggle.borderColor = {r = 0.3, g = 0.5, b = 0.3, a = 0.8}
        end

        if not self.generatorObj:isConnected() then
            self.connectBtn:setVisible(true)
        else
            self.btnGeneratorToggle:setVisible(true)
            self.btnRefuel:setVisible(true)
            self.btnFix:setVisible(true)
            if fuelPercentage < 100 then
                self.btnRefuel.backgroundColor = {r = 0.3, g = 0.22, b = 0.08, a = 0.9}
                self.btnRefuel.textColor = {r = 1, g = 0.9, b = 0.6, a = 1}
                self.btnRefuel:setEnable(true)
            else
                self.btnRefuel.backgroundColor = {r = 0.15, g = 0.15, b = 0.15, a = 0.9}
                self.btnRefuel.textColor = {r = 0.5, g = 0.5, b = 0.5, a = 1}
                self.btnRefuel:setEnable(false)
            end
            if generatorCondition < 100 then
                self.btnFix.backgroundColor = {r = 0.3, g = 0.3, b = 0.1, a = 0.9}
                self.btnFix.textColor = {r = 1, g = 0.9, b = 0.6, a = 1}
                self.btnFix:setEnable(true)
            else
                self.btnFix.backgroundColor = {r = 0.2, g = 0.2, b = 0.2, a = 0.9}
                self.btnFix.textColor = {r = 0.7, g = 0.7, b = 0.7, a = 1}
                self.btnFix:setEnable(false)
            end
        end
    end

    for _, row in ipairs(self.waterRows or {}) do
        local object = row.object
        if object and object:getObjectIndex() ~= -1 and object:getFluidContainer() then
            local amount, capacity = object:getFluidAmount(), object:getFluidCapacity()
            row.bar:setProgress(capacity > 0 and amount / capacity or 0)
            row.bar:setText(tostring(math.floor(amount)) .. "L")
            row.lblMax:setName(tostring(math.floor(capacity)) .. "L")

            row.btnMove:setVisible(true)
            row.btn:setVisible(true)
            if amount < capacity then
                row.btn.backgroundColor = {r = 0.1, g = 0.2, b = 0.4, a = 0.9}
                row.btn.textColor = {r = 0.6, g = 0.85, b = 1, a = 1}
                row.btn:setEnable(true)
            else
                row.btn.backgroundColor = {r = 0.15, g = 0.15, b = 0.2, a = 0.9}
                row.btn.textColor = {r = 0.5, g = 0.5, b = 0.6, a = 1}
                row.btn:setEnable(false)
            end
        else
            -- barrel was removed or destroyed since the dashboard opened
            row.bar:setProgress(0)
            row.bar:setText("-")
            row.lblMax:setName("-")
            row.btnMove:setVisible(false)
            row.btn:setVisible(false)
        end
    end
end

function ARIS.ISRVInteriorDashboard:onClose()
    self:setVisible(false)
    self:removeFromUIManager()
    ARIS.ISRVInteriorDashboard.instance = nil
end

function ARIS.ISRVInteriorDashboard:onFix()
    if not self.generatorObj then return end
    if self.character:getInventory():containsTypeRecurse("ElectronicsScrap") then
        ISTimedActionQueue.add(ISARISFixGenerator:new(self.character, self.faceObject, self.generatorObj))
    else
        self.character:Say(getText("IGUI_ARIS_NoElectronicsScrap"))
    end
end

function ARIS.ISRVInteriorDashboard:onConnect()
    if not self.generatorObj then return end
    ISTimedActionQueue.add(ISARISConnectGenerator:new(self.character, self.faceObject, self.generatorObj))
end

function ARIS.ISRVInteriorDashboard:onToggle()
    if not self.generatorObj then return end
    if not self.generatorObj:isActivated() and self.generatorObj:getFuelPercentage() <= 0 then
        self.character:Say(getText("IGUI_ARIS_NoFuel"))
        return
    end
    ISTimedActionQueue.add(ISARISToggleGenerator:new(self.character, self.faceObject, self.generatorObj, not self.generatorObj:isActivated()))
end

function ARIS.ISRVInteriorDashboard:onRefuel()
    if self.generatorObj and self.generatorObj:getFuel() >= self.generatorObj:getMaxFuel() then return end

    local invItems = self.character:getInventory():getItems()
    local invGas = nil
    for i = 0, invItems:size() - 1 do
        local invItem = invItems:get(i)
        if invItem then
            if invItem:getFluidContainer() and invItem:getFluidContainer():contains(Fluid.Petrol) then
                invGas = invItem
                break
            end
        end
    end

    if not invGas then
        self.character:Say(getText("IGUI_ARIS_NoGasCan"))
    else
        ISWorldObjectContextMenu.equip(self.character, self.character:getPrimaryHandItem(), invGas, true)
        ISTimedActionQueue.add(ISARISAddFuel:new(self.character, self.faceObject, self.generatorObj, invGas, 70 + (invGas:getFluidContainer():getAmount() * 40)));
    end
end

-- The water item in the main inventory that can pour into this barrel, the fullest one first
function ARIS.ISRVInteriorDashboard:findWaterFor(barrel)
    local invItems = self.character:getInventory():getItems()
    local best, bestAmount = nil, 0
    for i = 0, invItems:size() - 1 do
        local invItem = invItems:get(i)
        local fluid = invItem and invItem:getFluidContainer()
        if fluid and fluid:contains(Fluid.Water) and fluid:getAmount() > bestAmount and barrel:canTransferFluidFrom(fluid) then
            best, bestAmount = invItem, fluid:getAmount()
        end
    end
    return best
end

function ARIS.ISRVInteriorDashboard:onAddWater(button)
    local barrel = button and button.arisBarrel
    if not barrel or barrel:getObjectIndex() == -1 or not barrel:getFluidContainer() then return end
    if barrel:getFluidAmount() >= barrel:getFluidCapacity() then return end

    local invWater = self:findWaterFor(barrel)
    if not invWater then
        self.character:Say(getText("IGUI_ARIS_NoWater"))
        return
    end
    ISWorldObjectContextMenu.equip(self.character, self.character:getPrimaryHandItem(), invWater, true)
    ISTimedActionQueue.add(ISARISAddWater:new(self.character, self.faceObject, invWater, barrel))
end

-- Picks a new roof square for this barrel with a 3x3 cursor (ARIS_ISBarrelMoveCursor.lua).
-- The dashboard closes so the click goes to the world; Esc cancels the cursor.
function ARIS.ISRVInteriorDashboard:onMoveBarrel(button)
    local barrel = button and button.arisBarrel
    if not barrel or barrel:getObjectIndex() == -1 or not barrel:getSquare() then return end
    local character, faceObject = self.character, self.faceObject
    self:onClose()
    getCell():setDrag(ISARISBarrelMoveCursor:new(character, faceObject, barrel), character:getPlayerNum())
end

function ARIS.ISRVInteriorDashboard:onKeyPress(key)
    if key == Keyboard.KEY_ESCAPE then
        self:onClose()
        return true
    end
    return false
end

function ARIS.ISRVInteriorDashboard:update()
    if self.curSquare ~= self.character:getSquare() then
        self:onClose()
    end
    if self.updateIntervalCount > 10 then
        self:refreshData()
        self.updateIntervalCount = 0
    end
    self.updateIntervalCount = self.updateIntervalCount + 1
    ISPanel.update(self)
end

function ARIS.ISRVInteriorDashboard:prerender()
    ISPanel.prerender(self)
    local padGeneral = self.layout.pad
    local y = self.closeBtn.y + self.closeBtn.height + padGeneral * 2
    self:drawRect(padGeneral * 3, y, self.width - padGeneral * 6, 1, 0.4, 0.2, 0.3, 0.5)
    y = self.btnRefuel.y + self.btnRefuel.height + padGeneral * 2
    self:drawRect(padGeneral * 3, y, self.width - padGeneral * 6, 1, 0.4, 0.2, 0.3, 0.5)
end

function ARIS.ISRVInteriorDashboard:new(x, y, character, faceObject)
    -- Placeholder size: createChildren measures the real one and centres it on x, y
    local width = ARIS.ClientUI.scale(ARIS.ISRVInteriorDashboard.baseWidth)
    local height = ARIS.ClientUI.scale(ARIS.ISRVInteriorDashboard.baseHeight)
    local o = ISPanel:new(x - width / 2, y - height / 2, width, height)
    setmetatable(o, self)
    self.__index = self
    o.centerX = x
    o.centerY = y
    o.character = character
    o.backgroundColor = {r = 0.06, g = 0.06, b = 0.1, a = 0.94}
    o.borderColor = {r = 0.25, g = 0.35, b = 0.5, a = 0.9}
    o.moveWithMouse = true
    o.faceObject = faceObject
    o.generatorObj = nil
    o.waterObj = {}
    o.waterRows = {}
    o.curSquare = nil
    o.updateIntervalCount = 0
    return o
end