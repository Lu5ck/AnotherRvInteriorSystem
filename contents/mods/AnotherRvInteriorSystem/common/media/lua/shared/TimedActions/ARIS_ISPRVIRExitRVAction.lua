require "TimedActions/ISBaseTimedAction"

-- By adding this action, we can utilize the base game log system
ISARISExitRVAction = ISBaseTimedAction:derive("ISARISExitRVAction")

function ISARISExitRVAction:isValid()
    if ARIS.isPlayerInRvRegion(self.character) then
        return true
    end
    return false
end

function ISARISExitRVAction:update()
end

function ISARISExitRVAction:start()
end

function ISARISExitRVAction:stop()
    ISBaseTimedAction.stop(self)
end

function ISARISExitRVAction:perform()
    ISBaseTimedAction.perform(self)
end

function ISARISExitRVAction:complete()
    local tpX, tpY, tpZ = ARIS.getFallbackExitCoordiantes()

    local tempArr = {
        tpX = tpX,
        tpY = tpY,
        tpZ = tpZ
    }

    if ARIS.dbByLotID[self.lotID] then
        if ARIS.dbByLotID[self.lotID] and ARIS.dbByVehicleID[ARIS.dbByLotID[self.lotID].VehicleID] then
            tpX = ARIS.dbByVehicleID[ARIS.dbByLotID[self.lotID].VehicleID].LastLocationX
            tpY = ARIS.dbByVehicleID[ARIS.dbByLotID[self.lotID].VehicleID].LastLocationY
            tpZ = ARIS.dbByVehicleID[ARIS.dbByLotID[self.lotID].VehicleID].LastLocationZ
        end

        tempArr.VehicleID = ARIS.dbByLotID[self.lotID].VehicleID
        tempArr.tpX = tpX
        tempArr.tpY = tpY
        tempArr.tpZ = tpZ

        if ARIS.dbPlayerReturnPosition[self.character:getUsername()] then
            if ARIS.dbPlayerReturnPosition[self.character:getUsername()].seat then
                tempArr.seat = ARIS.dbPlayerReturnPosition[self.character:getUsername()].seat
            end

            if ARIS.dbPlayerReturnPosition[self.character:getUsername()].partID then
                tempArr.partID = ARIS.dbPlayerReturnPosition[self.character:getUsername()].partID
            end
        end
    end

    -- You cannot teleport normally while using TimedActions
    -- TimedActions would reset the X/Y when animation is completed
    -- If anybody figured out how to do it, let me know
    -- Workaround is use tick to do the teleport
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
        ARIS.serverWriteLog("[" .. self.character:getUsername() .. "] exited [" .. self.lotID .. "]")
    end

    return true
end

function ISARISExitRVAction:getDuration()
    if self.character:isTimedActionInstant() then
        return 1
    end
    return 60
end

function ISARISExitRVAction:new(character, lotID)
    local o = {}
    setmetatable(o, self)
    self.__index = self
    o.stopOnWalk = true
    o.stopOnRun = true
    o.character = character
    o.lotID = lotID
    o.maxTime = o:getDuration()

    return o
end