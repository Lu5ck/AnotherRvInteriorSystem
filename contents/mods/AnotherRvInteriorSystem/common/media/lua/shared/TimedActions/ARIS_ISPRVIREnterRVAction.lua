require "TimedActions/ISBaseTimedAction"

-- By adding this action, we can utilize the base game log system
ISARISEnterRVAction = ISBaseTimedAction:derive("ISARISEnterRVAction")

function ISARISEnterRVAction:isValid()
    return true
end

function ISARISEnterRVAction:update()
end

function ISARISEnterRVAction:start()
end

function ISARISEnterRVAction:stop()
    ISBaseTimedAction.stop(self)
end

function ISARISEnterRVAction:perform()
    if self.seat and self.character:getVehicle() then
        self.vehicle:exit(self.character)
    end
    ISBaseTimedAction.perform(self)
end

function ISARISEnterRVAction:complete()
    local vehicleID = ARIS.getVehicleID(self.vehicle)
    local lotID = nil
    local updateVehiclePos = true
    if vehicleID and ARIS.dbByVehicleID[vehicleID] then
        lotID = ARIS.dbByVehicleID[vehicleID].LotID
    end

    -- Look for free
    if not lotID then
        local vehicleName = tostring(self.vehicle:getScript():getFullName())
        local lotClass = ARIS.vehiclesData[vehicleName]
        local lotData = ARIS.lots[lotClass]

        if lotData and lotData.rooms then
            for i, room in ipairs(lotData.rooms) do
                local candidateID = lotClass .. "_" .. i
                if not ARIS.dbByLotID[candidateID] then
                    lotID = candidateID
                    ARIS.linkVehicleLot(self.character, {vehicle = self.vehicle, lotID = lotID})
                    updateVehiclePos = false
                    break
                end
            end
        end
    end

    -- No more free, someone claimed it, too bad
    if not lotID then return false end

    local tempArr

    if updateVehiclePos then
        tempArr = ARIS.getUpdateVehicleCoordinate(self.vehicle, vehicleID)
        if tempArr then
            ARIS.updateVehicleCoordinate(tempArr)
            if isServer() then
                sendServerCommand("ARIS", "updateClientVehicleCoordinate", tempArr)
            end
        end
    end

    tempArr = ARIS.getUpdateLotLastVisitedDateTime(lotID)
    ARIS.updateLotLastVisitedDateTime(tempArr)
    if isServer() then
        sendServerCommand("ARIS", "updateClientLotLastVisitedDateTime", tempArr)
    end

    local lotClass, lotIndex = ARIS.getLotClassID(lotID)
    local tpX = ARIS.lots[lotClass].rooms[lotIndex].sx + (ARIS.lots[lotClass].teleportOffset and ARIS.lots[lotClass].teleportOffset.x or 0)
    local tpY = ARIS.lots[lotClass].rooms[lotIndex].sy + (ARIS.lots[lotClass].teleportOffset and ARIS.lots[lotClass].teleportOffset.y or 0)
    local tpZ = ARIS.lots[lotClass].rooms[lotIndex].sz or 0

    tempArr = {
        tpX = tpX,
        tpY = tpY,
        tpZ = tpZ
    }

    if self.seat then
        if not ARIS.dbPlayerReturnPosition[self.character:getUsername()] then
            ARIS.dbPlayerReturnPosition[self.character:getUsername()] = {}
        end
        ARIS.dbPlayerReturnPosition[self.character:getUsername()].seat = self.seat
        ModData.add("ARIS.dbPlayerReturnPosition", ARIS.dbPlayerReturnPosition)
    end

    if self.partID then
        if not ARIS.dbPlayerReturnPosition[self.character:getUsername()] then
            ARIS.dbPlayerReturnPosition[self.character:getUsername()] = {}
        end
        ARIS.dbPlayerReturnPosition[self.character:getUsername()].partID = self.partID
        ModData.add("ARIS.dbPlayerReturnPosition", ARIS.dbPlayerReturnPosition)
    end

    -- You cannot teleport normally while using TimedActions
    -- TimedActions would reset the X/Y when animation is completed
    -- If anybody figured out how to do it, let me know
    -- Workaround is use tick to do the teleport

    -- Exclude client, includes server / sp / self host
    if isServer() then
        sendServerCommand(self.character,"ARIS", "teleportClientPre", nil)
        sendServerCommand(self.character,"ARIS", "teleportClientToCoordinate", tempArr)
    else
        ARIS.isTeleporting = true
        ARIS.tpTickPlayer = self.character
        ARIS.tpTickArg = tempArr
        Events.OnTick.Add(ARIS.tpStartTick)
    end

    if not (isClient() and not isServer()) then
        ARIS.serverWriteLog("[" .. self.character:getUsername() .. "] entered [" .. lotID .. "]")
    end

    return true
end

function ISARISEnterRVAction:getDuration()
    if self.character:isTimedActionInstant() then
        return 1
    end
    return 60
end

function ISARISEnterRVAction:new(character, vehicle, seat, partID)
    local o = {}
    setmetatable(o, self)
    self.__index = self
    o.stopOnWalk = true
    o.stopOnRun = true
    o.character = character
    o.vehicle = vehicle
    o.seat = seat
    o.partID = partID
    o.maxTime = o:getDuration()

    return o
end