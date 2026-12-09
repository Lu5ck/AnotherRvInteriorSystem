-- I am Another Vehicle Claim system mod author
-- I don't like to use loop for database so I will create multiple lookup tables if need to
-- Lookup table simply superior in performance as it grows larger, and popular MP server will grow larger

--[[
There are two key value pairs that form a database like lookup tables
ARIS.dbByLotID
ARIS.dbByVehicleID

ARIS.dbByLotID[lotID] = {
	VehicleID = xxx,
	AssignedDateTime = xxx,
	LastVisitedDateTime = xxx
}

ARIS.dbByVehicleID[vehicleID] = {
	LotID = xxx,
	LastLocationX = xxx,
	LastLocationY = xxx,
	LastLocationZ = xxx,
	LastLocationUpdateDateTime = xxx
}

lotID is a combination of lot class and lot index, eg normal_1
The ID can be split to get info from ARIS.lots

Player positions like which seat or car part they entered from is recorded
This full info is server-side only and never shared with any clients
When player exit the RV, the related info will be sent to client tp procedure
After tp completed, the user will tell the server to delete the related info

ARIS.dbPlayerReturnPosition[username] = {
	seat = index,
	partID = part name
}
--]]

if isClient() and not isServer() then
	return
end

ARIS.dbByLotID = ARIS.dbByLotID or nil
ARIS.dbByVehicleID = ARIS.dbByVehicleID or nil
ARIS.dbPlayerReturnPosition = ARIS.dbPlayerReturnPosition or nil

if Vehicles and not ARIS.oLowerCondition then
    ARIS.oLowerCondition = Vehicles.LowerCondition

	function Vehicles.LowerCondition(vehicle, part, elapsedMinutes)
		local vehicleID = ARIS.getVehicleID(vehicle)
		if vehicleID and ARIS.dbByVehicleID[vehicleID] then
			local tempArr = ARIS.getUpdateVehicleCoordinate(vehicle, vehicleID)
			if tempArr then
				ARIS.updateVehicleCoordinate(tempArr)
				if isServer() then
					sendServerCommand("ARIS", "updateClientVehicleCoordinate", tempArr)
				end
			end
		end
		return ARIS.oLowerCondition(vehicle, part, elapsedMinutes)
	end
end

-- OnClientCommand
function ARIS.updateServerLotLastVisitedDateTime(playerObj, args)
	if not args then return end
	ARIS.updateLotLastVisitedDateTime(args)
	sendServerCommand("ARIS", "updateClientLotLastVisitedDateTime", args)
end

-- OnClientCommand
function ARIS.updateServerVehicleCoordinate(playerObj, args)
	if not args then return end
	ARIS.updateVehicleCoordinate(args)
	sendServerCommand("ARIS", "updateClientVehicleCoordinate", args)
end

-- OnClientCommand
function ARIS.updateServerPlayerTeleportCompleted(playerObj, args)
	if not args or not args.username or args.inRV == nil then return end
	if not args.inRV and ARIS.dbPlayerReturnPosition[args.username] then
		ARIS.dbPlayerReturnPosition[args.username] = nil
		ModData.add("ARIS.dbPlayerReturnPosition", ARIS.dbPlayerReturnPosition)
	end
end

-- OnClientCommand
function ARIS.unlinkVehicle(playerObj, args)
	if not args or (not args.vehicle and not args.pzVehicleID) then return end
	local vehicle = args.vehicle
	if args.pzVehicleID and not vehicle then
		vehicle = getVehicleById(args.pzVehicleID)
	end
	local vehicleID = ARIS.getVehicleID(vehicle)
	if vehicleID and ARIS.dbByVehicleID[vehicleID] then
		local lotID = ARIS.dbByVehicleID[vehicleID].LotID
		ARIS.dbByVehicleID[vehicleID] = nil
		ARIS.dbByLotID[lotID] = nil

		ModData.add("ARIS.dbByVehicleID", ARIS.dbByVehicleID)
		ModData.add("ARIS.dbByLotID", ARIS.dbByLotID)

		local tempArr = {
			VehicleID = vehicleID,
			LotID = lotID
		}

		if isServer() then
			sendServerCommand("ARIS", "removeClientGlobalData", tempArr)
		else
			-- Single player: no server command reaches the client side, so update it here
			ARIS.onLotLinkChanged(lotID, false)
		end
	end
end

-- OnClientCommand
function ARIS.unlinkLot(playerObj, args)
	if not args or not args.lotID then return end
	local lotClass, lotIndex = ARIS.getLotClassID(args.lotID)
	if not lotClass or not lotIndex then return false end

	if ARIS.dbByLotID[args.lotID] then
		local vehicleID = ARIS.dbByLotID[args.lotID].VehicleID
		ARIS.dbByLotID[args.lotID] = nil
		ARIS.dbByVehicleID[vehicleID] = nil

		ModData.add("ARIS.dbByLotID", ARIS.dbByLotID)
		ModData.add("ARIS.dbByVehicleID", ARIS.dbByVehicleID)

		local tempArr = {
			VehicleID = vehicleID,
			LotID = args.lotID
		}

		if isServer() then
			sendServerCommand("ARIS", "removeClientGlobalData", tempArr)
		else
			-- Single player: no server command reaches the client side, so update it here
			ARIS.onLotLinkChanged(args.lotID, false)
		end
	end
end

-- OnClientCommand
function ARIS.linkVehicleLot(playerObj, args)
	if not args or not args.lotID or (not args.vehicle and not args.pzVehicleID) then return false end
	local vehicle = args.vehicle
	if args.pzVehicleID and not vehicle then
		vehicle = getVehicleById(args.pzVehicleID)
	end
	-- The vehicle may have been destroyed or unloaded since the client asked
	local vehicleID = ARIS.getVehicleID(vehicle)
	if not vehicleID then return false end
	local lotClass, lotIndex = ARIS.getLotClassID(args.lotID)
	if not lotClass or not lotIndex then return false end

	-- Typically only happen using admin related tools to force link
	-- Check and remove any existing links
	if ARIS.dbByVehicleID[vehicleID] then
		ARIS.unlinkVehicle(playerObj, { vehicle = vehicle })
	end

	if ARIS.dbByLotID[args.lotID] then
		ARIS.unlinkLot(playerObj, { lotID = args.lotID } )
	end

	-- Establish the new link
	local dateTime = getTimestamp()
	ARIS.dbByLotID[args.lotID] = {
		VehicleID = vehicleID,
		AssignedDateTime = dateTime
	}
	ARIS.dbByVehicleID[vehicleID] = {
		LotID = args.lotID,
		LastLocationX = math.floor(vehicle:getX()),
		LastLocationY = math.floor(vehicle:getY()),
		LastLocationZ = math.floor(vehicle:getZ()),
		LastLocationUpdateDateTime = dateTime
	}

	ModData.add("ARIS.dbByLotID", ARIS.dbByLotID)
	ModData.add("ARIS.dbByVehicleID", ARIS.dbByVehicleID)

	local tempArr = {
		VehicleID = vehicleID,
		LotID = args.lotID,
		AssignedDateTime = dateTime,
		LastLocationX = ARIS.dbByVehicleID[vehicleID].LastLocationX,
		LastLocationY = ARIS.dbByVehicleID[vehicleID].LastLocationY,
		LastLocationZ = ARIS.dbByVehicleID[vehicleID].LastLocationZ,
		LastLocationUpdateDateTime = dateTime
	}

	if isServer() then
		ARIS.addIntoTimeoutCache(args.lotID)
		sendServerCommand("ARIS", "addClientGlobalData", tempArr)
	else
		-- Single player: no server command reaches the client side, so update it here
		ARIS.onLotLinkChanged(args.lotID, true)
	end

end

-- Doesn't work, square can't store getModData()
function ARIS.updateSquareModData(playerObj, args)
	if not args.squareX or not args.squareY or not args.squareZ or not args.lotID then return end
	local square = getSquare(args.squareX, args.squareY, args.squareZ)
	if square then
		square:getModData().ARIS_LotID = args.lotID
		square:transmitModData()
	end
end

-- Vehicle IDs are large whole numbers; print them without an exponent
function ARIS.formatLogID(value)
	if type(value) == "number" and value == math.floor(value) then
		local ok, text = pcall(string.format, "%d", value)
		if ok then return text end
	end
	return tostring(value)
end

-- Server log line for an admin's Custom Link, written just before the link is made so it
-- can say which room the vehicle leaves and whose room it takes
function ARIS.logCustomLink(playerObj, args)
	if type(args) ~= "table" or not args.lotID then return end
	local vehicle = args.vehicle or (args.pzVehicleID and getVehicleById(args.pzVehicleID))
	if not vehicle or not ARIS.getLotClassID(args.lotID) then return end
	local vehicleID = ARIS.getVehicleID(vehicle)
	local script = vehicle:getScript() and vehicle:getScript():getFullName() or "?"
	local message = "Custom Link: " .. ARIS.getLogName(playerObj) .. " linked vehicle " .. ARIS.formatLogID(vehicleID)
		.. " (" .. tostring(script) .. ") to room " .. args.lotID
	local previous = vehicleID and ARIS.dbByVehicleID[vehicleID]
	if previous and previous.LotID and previous.LotID ~= args.lotID then
		message = message .. ", leaving room " .. previous.LotID
	end
	local occupant = ARIS.dbByLotID[args.lotID]
	if occupant and occupant.VehicleID ~= vehicleID then
		message = message .. ", taking it from vehicle " .. ARIS.formatLogID(occupant.VehicleID)
	end
	ARIS.serverWriteLog(message)
end

-- Limit call to specific functions for security reason
ARIS.OnClientCommand = function(moduleName, command, playerObj, args)
    if moduleName == "ARIS" then
        if ARIS[command] then
			if command == "linkVehicleLot" or command == "unlinkLot" or
				command == "setVehicleOverride" or command == "resetVehicleOverrides" then
				if not playerObj:getRole():hasCapability(Capability.ManipulateVehicle) then
					return
				end
			end
			if command == "linkVehicleLot" or
				command == "unlinkLot" or
				command == "setVehicleOverride" or
				command == "resetVehicleOverrides" or
				command == "unlinkVehicle" or
				command == "updateServerPlayerTeleportCompleted" or
				command == "updateServerVehicleCoordinate" or
				command == "updateServerLotLastVisitedDateTime" or
				command == "updateSquareModData" then
				if command == "linkVehicleLot" then
					ARIS.logCustomLink(playerObj, args)
				end
            	ARIS[command](playerObj, args)
			end
        end
    end
end

function ARIS.OnInitGlobalModData(isNewGame)
	-- Set global variable as this is frequently accessed
	ARIS.dbByLotID = ModData.getOrCreate("ARIS.dbByLotID")
	ARIS.dbByVehicleID = ModData.getOrCreate("ARIS.dbByVehicleID")
	ARIS.dbPlayerReturnPosition = ModData.getOrCreate("ARIS.dbPlayerReturnPosition")
	ARIS.buildRvTimeoutCache()
end

function ARIS.serverWriteLog(message)
	local msg = "[" .. getTimestamp() .. "] "
	msg = msg .. message
	writeLog("ARIS", msg)
end

Events.OnClientCommand.Add(ARIS.OnClientCommand)
Events.OnInitGlobalModData.Add(ARIS.OnInitGlobalModData)
