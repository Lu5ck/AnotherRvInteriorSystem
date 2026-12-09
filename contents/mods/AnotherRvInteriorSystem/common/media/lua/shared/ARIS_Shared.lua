ARIS = ARIS or {}

-- Filled by map mods. The framework holds no rooms, coordinates or vehicle list of its own.
-- ARIS.lots[lotClass]        = lot class definition with its rooms (see a map mod's *_Lots.lua)
-- ARIS.regions[name]         = { x1, y1, x2, y2 } world area a map occupies
-- ARIS.vehiclesData[vehicle] = lot class that vehicle uses. Map mods fill it while their
--                              *_Vehicles.lua loads; from game start it is rebuilt from
--                              what the map mods set (kept in ARIS.vehiclesMapDefault),
--                              with the admin's Vehicle Manager choices (ARIS.vehicleOverrides)
--                              on top
ARIS.lots = ARIS.lots or {}
ARIS.regions = ARIS.regions or {}
ARIS.vehiclesData = ARIS.vehiclesData or {}
ARIS.vehiclesMapDefault = ARIS.vehiclesMapDefault or nil
-- vehicle -> lot class, or false for "no RV interior". Global ModData "ARIS.vehicleOverrides"
-- that the server sends to every client. Single player and servers also keep it in
-- Zomboid/Lua/ARIS_VehicleOverrides.json, which outlives the world (see ARIS.usesVehicleOverridesFile).
ARIS.vehicleOverrides = ARIS.vehicleOverrides or {}
-- Goes up every time ARIS.vehiclesData is rebuilt, so open windows know to refresh
ARIS.vehiclesDataVersion = ARIS.vehiclesDataVersion or 0

-- Called by map mods to declare the world area their RV interiors occupy.
-- Coordinates are inclusive world tile coordinates. Registering the same name again replaces it.
function ARIS.addRegion(name, x1, y1, x2, y2)
    ARIS.regions[name] = {
        x1 = math.min(x1, x2), y1 = math.min(y1, y2),
        x2 = math.max(x1, x2), y2 = math.max(y1, y2)
    }
end

-- We assigned square moddata with lotClass_roomID so we don't need to loop again
-- Mainly used when exiting RV
function ARIS.getPlayerAtWhichLot(playerObj)
    if ARIS.isPlayerInRvRegion(playerObj) then
        local square = playerObj:getSquare()
        if square then
            if square:getModData().ARIS_LotID then
                return square:getModData().ARIS_LotID
            else
                if square:getBuilding() then
                    local px = math.floor(playerObj:getX())
                    local py = math.floor(playerObj:getY())
                    local pz = math.floor(playerObj:getZ())
                    for lotName, lotData in pairs(ARIS.lots) do
                        if lotData.rooms then
                            for i, room in ipairs(lotData.rooms) do
                                if px >= room.sx and px <= room.ex and py >= room.sy and py <= room.ey and pz >= room.sz and pz <= room.ez then
                                    local lotID = lotName .. "_" .. i
                                    -- Doesn't work, square can't store getModData()
                                    --[[
                                    if isClient() and not isServer() then
                                        sendClientCommand(player, "ARIS", "updateSquareModData", { squareX = px, squareY = py, squareZ = pz, lotID = lotID })
                                    else
                                        ARIS.updateSquareModData(playerObj, { squareX = px, squareY = py, squareZ = pz, lotID = lotID })
                                    end
                                    ]]--
                                    return lotID
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

-- Mainly used for context menu

function ARIS.isPlayerInRvRegion(playerObj)
    local px = math.floor(playerObj:getX())
    local py = math.floor(playerObj:getY())

    return ARIS.isCoordinateInRvRegion(px, py)
end

-- Regions come from map mods through ARIS.addRegion
function ARIS.isCoordinateInRvRegion(vX, vY, vZ)
    for _, r in pairs(ARIS.regions) do
        if vX >= r.x1 and vX <= r.x2 and vY >= r.y1 and vY <= r.y2 then
            return true
        end
    end

    return false
end

function ARIS.getVehicleID(vehicle)
    if not vehicle then return nil end
    if instanceof(vehicle, "VirtualVehicle") then return nil end

    local vehicleID = vehicle:getModData().SQLID
    if vehicleID then
        return vehicleID
    elseif isServer() or (not isServer() and not isClient()) then
        vehicleID = tonumber(getTimestamp() .. vehicle:getSqlId())
        vehicle:getModData().SQLID = vehicleID
        vehicle:transmitModData()
        return vehicleID
    end

    return nil
end

function ARIS.getLotClassID(lotID)
    if not lotID then return nil, nil end
    local lotClass, lotIndex = lotID:match("^(.-)_(%d+)$")
    if lotIndex then lotIndex = tonumber(lotIndex) end
    if lotClass and lotIndex then
        if ARIS.lots[lotClass] and ARIS.lots[lotClass].rooms[lotIndex] then
            return lotClass, lotIndex
        end
    end
    return nil, nil
end

function ARIS.getFallbackExitCoordiantes()
    local raw = SandboxVars.ARIS.FallbackExitCoordiantes
    if not raw then raw = "" end
    local x, y, z = raw:match("^(-?%d+),(-?%d+),(-?%d+)$")

    if not x or not y or not z or not string.match(x, "^%d+$") or not string.match(y, "^%d+$") or not string.match(z, "^%d+$") then
        x, y, z = 10852, 9846, 0
    else
        x, y, z = tonumber(x), tonumber(y), tonumber(z)
    end
    return x, y, z
end

if ISDestroyStuffAction and not ARIS.oISDestroyStuffAction then
    ARIS.oISDestroyStuffAction = ISDestroyStuffAction.new
    function ISDestroyStuffAction:new(character, item, cornerCounter)
        if isClient() and ARIS.isPlayerInRvRegion(character) then
            if not character:getRole():hasCapability(Capability.UseBrushToolManager) then
                if (item:getType() == IsoObjectType.wall or item:getType() == IsoObjectType.lightswitch) and not instanceof(item, "IsoThumpable") then
                    character:Say(getText("ContextMenu_ARIS_NoDestroy"))
                    local temp = {
                        ignoreAction = true
                    }
                    return temp
                end
            end
        end
        return ARIS.oISDestroyStuffAction(self, character, item, cornerCounter)
    end
end

function ARIS.getUpdateVehicleCoordinate(vehicle, vehicleID)
    local curX = math.floor(vehicle:getX())
    local curY = math.floor(vehicle:getY())
    local curZ = math.floor(vehicle:getZ())

	if not vehicleID then
		vehicleID = ARIS.getVehicleID(vehicle)
	end

    if ARIS.dbByVehicleID[vehicleID].LastLocationX ~= curX or ARIS.dbByVehicleID[vehicleID].LastLocationY ~= curY or ARIS.dbByVehicleID[vehicleID].LastLocationZ ~= curZ then
        ARIS.dbByVehicleID[vehicleID].LastLocationX = curX
        ARIS.dbByVehicleID[vehicleID].LastLocationY = curY
        ARIS.dbByVehicleID[vehicleID].LastLocationZ = curZ
        ARIS.dbByVehicleID[vehicleID].LastLocationUpdateDateTime = getTimestamp()

        local tempArr = {
            VehicleID = vehicleID,
            LastLocationX = curX,
            LastLocationY = curY,
            LastLocationZ = curZ,
            LastLocationUpdateDateTime = ARIS.dbByVehicleID[vehicleID].LastLocationUpdateDateTime
        }
        return tempArr
    end
    return nil
end

function ARIS.updateVehicleCoordinate(args)
	if not args and not args.VehicleID and not args.LastLocationX and not args.LastLocationY and not args.LastLocationZ and not args.LastLocationUpdateDateTime and not ARIS.dbByVehicleID then return end
    if ARIS.dbByVehicleID and ARIS.dbByVehicleID[args.VehicleID] then
        ARIS.dbByVehicleID[args.VehicleID].LastLocationX = args.LastLocationX
        ARIS.dbByVehicleID[args.VehicleID].LastLocationY = args.LastLocationY
        ARIS.dbByVehicleID[args.VehicleID].LastLocationZ = args.LastLocationZ
        ARIS.dbByVehicleID[args.VehicleID].LastLocationUpdateDateTime = args.LastLocationUpdateDateTime

        -- Exclude client, includes server / sp / self host
        if not (isClient() and not isServer()) then
            ModData.add("ARIS.dbByVehicleID", ARIS.dbByVehicleID)
        end
    end
end

function ARIS.getUpdateLotLastVisitedDateTime(lotID)
    if lotID then
        if ARIS.dbByLotID[lotID] then
            local datetime = getTimestamp()

            local tempArr = {
                LotID = lotID,
                LastVisitedDateTime = datetime
            }

            return tempArr
        end
    end

    return nil
end

function ARIS.updateLotLastVisitedDateTime(args)
    if args and args.LotID and args.LastVisitedDateTime then
        if ARIS.dbByLotID[args.LotID] then
            ARIS.dbByLotID[args.LotID].LastVisitedDateTime = args.LastVisitedDateTime

            -- Exclude client, includes server / sp / self host
            if not (isClient() and not isServer()) then
                ModData.add("ARIS.dbByLotID", ARIS.dbByLotID)
            end
        end
    end
end

-- The map mods' entries, copied the first time they are needed: by then (game start) every
-- *_Vehicles.lua has loaded, and nothing has rebuilt ARIS.vehiclesData yet
function ARIS.getVehiclesMapDefault()
    if not ARIS.vehiclesMapDefault then
        ARIS.vehiclesMapDefault = {}
        for vehicle, lotClass in pairs(ARIS.vehiclesData) do
            ARIS.vehiclesMapDefault[vehicle] = lotClass
        end
    end
    return ARIS.vehiclesMapDefault
end

-- Rebuilds ARIS.vehiclesData: the map mods' entries with the Vehicle Manager's on top.
-- The table is refilled in place, so code holding a reference to it sees the change.
function ARIS.rebuildVehiclesData()
    local mapDefault = ARIS.getVehiclesMapDefault()

    local keys = {}
    for vehicle, _ in pairs(ARIS.vehiclesData) do
        table.insert(keys, vehicle)
    end
    for _, vehicle in ipairs(keys) do
        ARIS.vehiclesData[vehicle] = nil
    end
    for vehicle, lotClass in pairs(mapDefault) do
        ARIS.vehiclesData[vehicle] = lotClass
    end
    for vehicle, lotClass in pairs(ARIS.vehicleOverrides) do
        if lotClass == false then
            ARIS.vehiclesData[vehicle] = nil
        elseif type(lotClass) == "string" and lotClass ~= "" then
            ARIS.vehiclesData[vehicle] = lotClass
        end
    end
    ARIS.vehiclesDataVersion = ARIS.vehiclesDataVersion + 1
end

-- Uses a new set of admin overrides (the ModData table itself, or {} for none)
function ARIS.applyVehicleOverrides(overrides)
    if type(overrides) ~= "table" then overrides = {} end
    ARIS.vehicleOverrides = overrides
    ARIS.rebuildVehiclesData()
end

-- Whether this game keeps the Vehicle Manager's overrides in Zomboid/Lua/ARIS_VehicleOverrides.json:
-- single player and servers (dedicated or hosted) do; a client connected to a server
-- doesn't, it only gets the table from the server
function ARIS.usesVehicleOverridesFile()
    return not (isClient() and not isServer())
end

-- The lot class a vehicle would use without the Vehicle Manager and where it comes from
-- ("map"), or nil when it has no RV interior
function ARIS.getVehicleDefault(vehicle)
    local lotClass = ARIS.getVehiclesMapDefault()[vehicle]
    if lotClass then
        return lotClass, "map"
    end
    return nil, nil
end

-- Full names of the vehicle scripts the game has loaded, as a set. Burnt wrecks (scripts
-- without parts) are left out: they can't be driven.
function ARIS.getVehicleScriptSet()
    if ARIS.vehicleScriptSet then return ARIS.vehicleScriptSet end
    local set = {}
    local scripts = getScriptManager():getAllVehicleScripts()
    for i = 1, scripts:size() do
        local script = scripts:get(i - 1)
        if script:getPartCount() > 0 then
            set[script:getFullName()] = script
        end
    end
    ARIS.vehicleScriptSet = set
    return set
end