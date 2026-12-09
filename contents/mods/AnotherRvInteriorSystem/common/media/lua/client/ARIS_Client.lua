if not isClient() and isServer() then
	return
end

ARIS.dbByLotID = ARIS.dbByLotID or nil
ARIS.dbByVehicleID = ARIS.dbByVehicleID or nil
ARIS.freeRoomCounts = ARIS.freeRoomCounts or {}
ARIS.trackVehiclePositionDateTime = ARIS.trackVehiclePositionDateTime or nil

-- Instead of looping the database everytime encountering a vehicle
-- WE just cache the free room counts
function ARIS.calculateFreeRoom()
    -- Count how many rooms there are for each lot class
    for lotName, lotData in pairs(ARIS.lots) do
        if lotData.rooms then
            ARIS.freeRoomCounts[lotName] = #lotData.rooms
        end
    end

    -- Subtract occupied rooms
    for lotID, _ in pairs(ARIS.dbByLotID) do
        local lotName = ARIS.getLotClassID(lotID)
        if lotName and ARIS.freeRoomCounts[lotName] then
            ARIS.freeRoomCounts[lotName] = ARIS.freeRoomCounts[lotName] - 1
        end
    end
end

-- A room was linked (isTaken) or released: keep this client's free room count and the
-- open Custom Link window up to date. Multiplayer clients get here from the server's
-- addClientGlobalData / removeClientGlobalData; single player calls it straight from the
-- server code, which runs in the same game.
function ARIS.onLotLinkChanged(lotID, isTaken)
    local lotClass = ARIS.getLotClassID(lotID)
    if lotClass and ARIS.freeRoomCounts[lotClass] then
        if isTaken then
            ARIS.freeRoomCounts[lotClass] = ARIS.freeRoomCounts[lotClass] - 1
        else
            ARIS.freeRoomCounts[lotClass] = ARIS.freeRoomCounts[lotClass] + 1
        end
    end

    if ARIS.customLink_instance ~= nil then
        ARIS.customLink_instance:data_onChange(lotID, isTaken)
    end
end

function ARIS.ClientOnReceiveGlobalModData(key, modData)
    if key == "ARIS.vehicleOverrides" then
        -- Sent at login and whenever an admin changes them in the Vehicle Manager
        ARIS.applyVehicleOverrides(modData)
    end
    if key == "ARIS.dbByLotID" then
        ARIS.dbByLotID = modData
        ARIS.calculateFreeRoom()
    end
    if key == "ARIS.dbByVehicleID" then
        ARIS.dbByVehicleID = modData
    end
end

function ARIS.ClientCheckDbExist()
	if not ARIS.dbByLotID or not ARIS.dbByVehicleID then
		ARIS.ClientForceSync()
		return false
	end
    return true
end

function ARIS.ClientForceSync()
	ModData.request("ARIS.dbByLotID")
	ModData.request("ARIS.dbByVehicleID")
	ModData.request("ARIS.vehicleOverrides")
end

function ARIS.AfterGameStart()
    Events.OnServerCommand.Add(ARIS.OnServerCommand)
	ARIS.ClientForceSync()
    if not isClient() and not isServer() then
        ARIS.calculateFreeRoom()
    end
    ARIS.trackVehiclePositionDateTime = getTimestamp()
    Events.OnTick.Add(ARIS.trackVehiclePositionTick)
	Events.OnTick.Remove(ARIS.AfterGameStart)
end

function ARIS.ClientEveryHours()
    local player = getPlayer()
    local lotID = ARIS.getPlayerAtWhichLot(player)
    if lotID then
        local tempArr = ARIS.getUpdateLotLastVisitedDateTime(lotID)
        if tempArr then
        -- Exclude client, includes server / sp / self host
            if not (isClient() and not isServer()) then
                ARIS.updateLotLastVisitedDateTime(tempArr)
            else
                sendClientCommand(player, "ARIS", "updateServerLotLastVisitedDateTime", tempArr)
            end
        end
    end
end

function ARIS.trackVehiclePositionTick()
    local player = getPlayer()
    if player:isDriving() and getTimestamp() - ARIS.trackVehiclePositionDateTime >= SandboxVars.ARIS.VehiclePositionUpdateThrottle then
        local vehicle = player:getVehicle()
        local vehicleID = ARIS.getVehicleID(vehicle)
        if vehicle then
            if vehicleID and ARIS.dbByVehicleID and ARIS.dbByVehicleID[vehicleID] then
                local tempArr = ARIS.getUpdateVehicleCoordinate(vehicle, vehicleID)
                if tempArr then
                    sendClientCommand(player, "ARIS", "updateServerVehicleCoordinate", tempArr)
                end
            end

            vehicle = vehicle:getVehicleTowing()
            vehicleID = ARIS.getVehicleID(vehicle)
            if vehicleID and ARIS.dbByVehicleID and ARIS.dbByVehicleID[vehicleID] then
                local tempArr = ARIS.getUpdateVehicleCoordinate(vehicle, vehicleID)
                if tempArr then
                    sendClientCommand(player, "ARIS", "updateServerVehicleCoordinate", tempArr)
                end
            end
        end
        ARIS.trackVehiclePositionDateTime = getTimestamp()
    end
end

-- OnServerCommand
function ARIS.addClientGlobalData(args)
    if not args then return end
	if not ARIS.ClientCheckDbExist() then return end

    ARIS.dbByLotID[args.LotID] = {
        VehicleID = args.VehicleID,
        AssignedDateTime = args.AssignedDateTime
    }
    ARIS.dbByVehicleID[args.VehicleID] = {
        LotID = args.LotID,
        LastLocationX = args.LastLocationX,
        LastLocationY = args.LastLocationY,
        LastLocationZ = args.LastLocationZ,
        LastLocationUpdateDateTime = args.LastLocationUpdateDateTime
    }

    ARIS.onLotLinkChanged(args.LotID, true)
end

-- OnServerCommand
function ARIS.removeClientGlobalData(args)
    if not args then return end
	if not ARIS.ClientCheckDbExist() then return end

    if not ARIS.dbByLotID[args.LotID] then
		ARIS.ClientForceSync()
		return
    end

    if not ARIS.dbByVehicleID[args.VehicleID] then
		ARIS.ClientForceSync()
		return
    end

    ARIS.dbByLotID[args.LotID] = nil
    ARIS.dbByVehicleID[args.VehicleID] = nil

    ARIS.onLotLinkChanged(args.LotID, false)
end

-- OnServerCommand
function ARIS.updateClientVehicleCoordinate(args)
    if not args then return end
    ARIS.updateVehicleCoordinate(args)
end

-- OnServerCommand
function ARIS.updateClientLotLastVisitedDateTime(args)
    if not args then return end
    ARIS.updateLotLastVisitedDateTime(args)
end

ARIS.OnServerCommand = function(moduleName, command, playerObj, args)
    if moduleName == "ARIS" then
        if ARIS[command] then
            ARIS[command](playerObj, args)
        end
    end
end


Events.OnTick.Add(ARIS.AfterGameStart)
Events.OnReceiveGlobalModData.Add(ARIS.ClientOnReceiveGlobalModData)
Events.EveryHours.Add(ARIS.ClientEveryHours)