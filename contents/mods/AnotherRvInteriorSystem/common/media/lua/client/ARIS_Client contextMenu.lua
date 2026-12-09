require "ARIS_Client_UI_Utilities"

if not isClient() and isServer() then
	return
end

-- target, button, parem1, parem2
function ARIS.dialogueConfirm_onButton(player, btn, option, object)
    if btn.internal == "NO" then return end
    if option == "unlinkVehicle" then
        if isClient() then
            sendClientCommand(player, "ARIS", "unlinkVehicle", { pzVehicleID = object:getId() })
        else
            ARIS.unlinkVehicle(player, { vehicle = object })
        end
    elseif option == "unlinkLot" then
        if isClient() then
            sendClientCommand(player, "ARIS", "unlinkLot", { lotID = object })
        else
            ARIS.unlinkLot(player, { lotID = object })
        end
    end
end

function ARIS.dialogueConfirm(playerNum, message, option, object)
    if ARIS.dialogueConfirm_instance ~= nil then
        ARIS.dialogueConfirm_instance:close()
        ARIS.dialogueConfirm_instance:removeFromUIManager()
        ARIS.dialogueConfirm_instance = nil
    end
    local width, height = ARIS.ClientUI.scale(250), ARIS.ClientUI.scale(100)
    local x, y = ARIS.ClientUI.centerOnScreen(width, height)
    ARIS.dialogueConfirm_instance = ISModalDialog:new(x, y, width, height, message, true, getSpecificPlayer(playerNum), ARIS.dialogueConfirm_onButton, playerNum, option, object )
    ARIS.dialogueConfirm_instance:initialise()
    ARIS.dialogueConfirm_instance:addToUIManager()
end

function ARIS.enterRV(playerObj, vehicle, seat, partID)
    if ISTimedActionQueue.hasActionType(playerObj, "ISARISEnterRVAction") then return end
    ISTimedActionQueue.add(ISARISEnterRVAction:new(playerObj, vehicle, seat, partID))
end

function ARIS.exitRV(playerObj, lotID)
    if lotID then
        if ISTimedActionQueue.hasActionType(playerObj, "ISARISExitRVAction") then return end
        ISTimedActionQueue.add(ISARISExitRVAction:new(playerObj, lotID))
    else
        playerObj:setHaloNote(getText("IGUI_ARIS_No_Lot_Found"), 250, 250, 250, 300)
    end
end

-- Add Radial Menu
if ISVehicleMenu and not ARIS.oShowRadialMenu then
    ARIS.oShowRadialMenu = ISVehicleMenu.showRadialMenu
    function ISVehicleMenu.showRadialMenu(playerObj)
        ARIS.oShowRadialMenu(playerObj)

        local vehicle = ISVehicleMenu.getVehicleToInteractWith(playerObj)
        if not vehicle then return end

        local vehicleName = tostring(vehicle:getScript():getFullName())
        if not ARIS.vehiclesData[vehicleName] then return end
        -- No loaded map provides rooms for this vehicle's lot class
        local lotData = ARIS.lots[ARIS.vehiclesData[vehicleName]]
        if not lotData or not lotData.rooms then return end

        local hasLotID = false

        if ARIS.getVehicleID(vehicle) then
            if ARIS.dbByVehicleID[ARIS.getVehicleID(vehicle)] then
                -- Has assigned room
                hasLotID = true
            end
        end

        -- If there is no free room nor assigned room
        if ARIS.freeRoomCounts[ARIS.vehiclesData[vehicleName]] <= 0 and not hasLotID then return end

        local addRadial = false
        local tempArr = {}

        if not addRadial and ARIS.lots[ARIS.vehiclesData[vehicleName]].requiresSeat then
            if playerObj:isSeatedInVehicle() then
                addRadial = true
                tempArr.seat = vehicle:getSeat(playerObj)
            end
        end

        if not addRadial and ARIS.lots[ARIS.vehiclesData[vehicleName]].requiresTrunk and not playerObj:isSeatedInVehicle() then
            local interactablePart = vehicle:getUseablePart(playerObj)
            if interactablePart then
                if ARIS.lots[ARIS.vehiclesData[vehicleName]].trunkParts[interactablePart:getId()] then
                    if not interactablePart:getDoor():isLocked() then
                        addRadial = true
                        tempArr.partID = interactablePart:getId()
                    elseif interactablePart:getDoor():isLocked() and vehicle:canUnlockDoor(interactablePart, playerObj) then
                        addRadial = true
                        tempArr.partID = interactablePart:getId()
                    end
                end
            end
        end

        if AVCS and AVCS.checkPermission then
            local checkResult = AVCS.checkPermission(playerObj, vehicle)
            checkResult = AVCS.getSimpleBooleanPermission(checkResult)
            if not checkResult then
                addRadial = false
            end
        end

        if addRadial then
            local menu = getPlayerRadialMenu(playerObj:getPlayerNum())
            menu:addSlice(getText("IGUI_ARIS_RV_Slice"), getTexture("media/textures/rvInteriorEnter.png"), ARIS.enterRV, playerObj, vehicle, tempArr.seat, tempArr.partID)
        end
    end
end

function ARIS.openRvDashboard(playerObj, faceObject)
	local props = faceObject:getSprite() and faceObject:getSprite():getProperties()
    local dir = nil
	if props and props:has(IsoFlagType.attachedN) then dir = IsoDirections.N
	elseif props and props:has(IsoFlagType.attachedS) then dir = IsoDirections.S
	elseif props and props:has(IsoFlagType.attachedW) then dir = IsoDirections.W
	elseif props and props:has(IsoFlagType.attachedE) then dir = IsoDirections.E
	end
    local adjacent = AdjacentFreeTileFinder.FindEdge(faceObject:getSquare(), dir, playerObj, true)
    if adjacent then
        if adjacent ~= playerObj:getCurrentSquare() then
            ISTimedActionQueue.add(ISWalkToTimedAction:new(playerObj, adjacent))
        end
    end

    ISTimedActionQueue.add(ISARISDashboardInfoAction:new(playerObj, faceObject))
end

function ARIS.getAdminContextMenu(context, playerNum)
    if not context then return false end
    local contextMenu = nil
    local subMenu = nil

    if #context.options > 0 then
        for i = 1, #context.options, 1 do
            local option = context.options[i];
            if option.name == "Admin [Mods]" then
                contextMenu = option
                subMenu = context:getSubMenu(contextMenu.subOption)
                break
            end
        end
    end

    if not contextMenu then
        contextMenu = context:addOption("Admin [Mods]", playerNum, nil, nil)
        subMenu = ISContextMenu:getNew(context)
        context:addSubMenu(contextMenu, subMenu)
    end

    local rvMenu
    local rvSubMenu
    if #subMenu.options > 0 then
        for i = 1, #subMenu.options, 1 do
            local option = subMenu.options[i];
            if option.name == getText("ContextMenu_ARIS_AdminSubMenu") then
                rvMenu = option
                rvSubMenu = subMenu:getSubMenu(rvMenu.subOption)
                break
            end
        end
    end

    if not rvSubMenu then
        rvMenu = subMenu:addOption(getText("ContextMenu_ARIS_AdminSubMenu"), playerNum, nil, nil)
        rvSubMenu = ISContextMenu:getNew(subMenu)
        subMenu:addSubMenu(rvMenu, rvSubMenu)
    end

    return rvSubMenu
end

function ARIS.doAdminInfoTooltip(context, vehicleID, lotID, square)
    local lot
    local vehicle

    if vehicleID or lotID then
        if vehicleID then
            if ARIS.dbByVehicleID[vehicleID] then
                lotID = ARIS.dbByVehicleID[vehicleID].LotID
            end
        end

        if lotID then
            if ARIS.dbByLotID[lotID] then
                vehicleID = ARIS.dbByLotID[lotID].VehicleID
                lot = ARIS.dbByLotID[lotID]
            end
        end

        if vehicleID then
            if ARIS.dbByVehicleID[vehicleID] then
                vehicle = ARIS.dbByVehicleID[vehicleID]
            end
        end
    end

    local option = context:addOption(getText("ContextMenu_ARIS_RvInfo"))
    option.iconTexture = getTexture("media/textures/Item_Plumpabug_Left.png")
    option.toolTip = ISToolTip:new()
    option.toolTip:initialise()
    option.toolTip:setVisible(false)

    local lotClass, lotIndex = ARIS.getLotClassID(lotID)
    local infoText = "Lot Info\n"
    infoText = infoText .. "Class = " .. (lotClass or "") .. "\n"
    infoText = infoText .. "Index = " .. (lotIndex or "") .. "\n"
    infoText = infoText .. "Assigned = " .. (lot and lot.AssignedDateTime and os.date("%d-%b-%y, %H:%M:%S", lot.AssignedDateTime) or "") .. "\n"
    infoText = infoText .. "Last Visited = " .. (lot and lot.LastVisitedDateTime and os.date("%d-%b-%y, %H:%M:%S", lot.LastVisitedDateTime) or "") .. "\n"

    --[[
    local squareInfo = "NIL"
    if square then
        if square:getModData().ARIS_LotID then
            squareInfo = "Yes"
        else
            squareInfo = "No"
        end
    end
    infoText = infoText .. "Sq ModData = " .. squareInfo
    ]]--

    infoText = infoText .. "\nVehicle info\n"
    infoText = infoText .. "ID = " .. (vehicleID or "") .. "\n"
    local vehicleLocation
    if vehicle then
        vehicleLocation = vehicle.LastLocationX .. "," .. vehicle.LastLocationY .. "," .. vehicle.LastLocationZ
    end
    infoText = infoText .. "Location = " .. (vehicleLocation or "") .. "\n"
    infoText = infoText .. "Last Updated = " .. (vehicle and vehicle.LastLocationUpdateDateTime and os.date("%d-%b-%y, %H:%M:%S", vehicle.LastLocationUpdateDateTime) or "")
    option.toolTip.description = infoText
end

-- Adds an admin window to the admin RV Interior submenu unless it is already there. The
-- vehicle menu runs first, so right-clicking a vehicle opens the window on that vehicle.
function ARIS.addAdminWindowOption(rvMenu, textKey, playerNum, openFunction, param1, param2)
    local text = getText(textKey)
    for _, option in ipairs(rvMenu.options) do
        if option.name == text then return option end
    end
    local option = rvMenu:addOption(text, playerNum, openFunction, param1, param2)
    option.iconTexture = getTexture("media/textures/rvInteriorEnter.png")
    return option
end

-- Room Manager on a room (lotID) or a room type (lotClass)
function ARIS.addAdminManagerOption(rvMenu, playerNum, lotID, lotClass)
    return ARIS.addAdminWindowOption(rvMenu, "ContextMenu_ARIS_AdminManager", playerNum, ARIS.openRVInteriorAdmin, lotID, lotClass)
end

-- Vehicle Manager on a vehicle model
function ARIS.addVehicleManagerOption(rvMenu, playerNum, vehicleName)
    return ARIS.addAdminWindowOption(rvMenu, "ContextMenu_ARIS_VehicleManager", playerNum, ARIS.openRVVehicleAdmin, vehicleName)
end

if ISVehicleMenu and not ARIS.oMenuOutsideVehicle then
    ARIS.oMenuOutsideVehicle = ISVehicleMenu.FillMenuOutsideVehicle

    function ISVehicleMenu.FillMenuOutsideVehicle(playerNum, context, vehicle, test)
        ARIS.oMenuOutsideVehicle(playerNum, context, vehicle, test)
        local vehicleName = tostring(vehicle:getScript():getFullName())
        local playerObj = getSpecificPlayer(playerNum)
        if not ((not isClient() and not isServer()) or playerObj:getRole():hasCapability(Capability.ManipulateVehicle)) then
            return
        end

        local rvMenu = ARIS.getAdminContextMenu(context, playerNum)
        -- A vehicle without a room type only gets the Vehicle Manager, where it can be given one
        if not ARIS.vehiclesData[vehicleName] then
            ARIS.addVehicleManagerOption(rvMenu, playerNum, vehicleName)
            return
        end

        local vehicleID = ARIS.getVehicleID(vehicle)
        ARIS.doAdminInfoTooltip(rvMenu, vehicleID, nil, nil)
        local linkedLotID = vehicleID and ARIS.dbByVehicleID and ARIS.dbByVehicleID[vehicleID] and ARIS.dbByVehicleID[vehicleID].LotID
        ARIS.addAdminManagerOption(rvMenu, playerNum, linkedLotID, ARIS.vehiclesData[vehicleName])
        ARIS.addVehicleManagerOption(rvMenu, playerNum, vehicleName)
        rvMenu:addOption(getText("ContextMenu_ARIS_CustomLink"), playerNum, ARIS.openISRVInteriorCustomLink, vehicle)
        if vehicleID and ARIS.dbByVehicleID[vehicleID] then
            rvMenu:addOption(getText("ContextMenu_ARIS_UnlinkVehicle"), playerNum, ARIS.dialogueConfirm, getText("ContextMenu_ARIS_ConfirmUnlinkVehicleMessage"), "unlinkVehicle", vehicle)
        end
    end
end

function ARIS.OnFillWorldObjectContextMenu(playerNum, context, worldObjects)
    local playerObj = getSpecificPlayer(playerNum)
    local lotID = nil

    if ARIS.isPlayerInRvRegion(playerObj) then
        lotID = ARIS.getPlayerAtWhichLot(playerObj)
        if lotID then
            local option = context:addOption(getText("ContextMenu_ARIS_Exit_RV"), playerObj, ARIS.exitRV, lotID)
            if option then
                option.iconTexture = getTexture("media/textures/rvInteriorEnter.png")
            end

            if ISWorldObjectContextMenu.fetchVars.lightSwitch then
                context:addOption(getText("ContextMenu_ARIS_Dashboard"), playerObj, ARIS.openRvDashboard, ISWorldObjectContextMenu.fetchVars.lightSwitch)
            end

            if (not isClient() and not isServer()) or playerObj:getRole():hasCapability(Capability.ManipulateVehicle) then
                local rvMenu = ARIS.getAdminContextMenu(context, playerNum)
                ARIS.doAdminInfoTooltip(rvMenu, nil, lotID, playerObj:getSquare())

                if ARIS.dbByLotID[lotID] then
                    rvMenu:addOption(getText("ContextMenu_ARIS_UnlinkLot"), playerNum, ARIS.dialogueConfirm, getText("ContextMenu_ARIS_ConfirmUnlinkLotMessage"), "unlinkLot", lotID)
                end
            end
        end
    end

    -- Admins can open the managers from anywhere; inside a room the Room Manager opens on it
    if (not isClient() and not isServer()) or playerObj:getRole():hasCapability(Capability.ManipulateVehicle) then
        local rvMenu = ARIS.getAdminContextMenu(context, playerNum)
        ARIS.addAdminManagerOption(rvMenu, playerNum, lotID, nil)
        ARIS.addVehicleManagerOption(rvMenu, playerNum, nil)
    end
end

Events.OnFillWorldObjectContextMenu.Add(ARIS.OnFillWorldObjectContextMenu)
