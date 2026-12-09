if not isClient() and isServer() then
	return
end

ARIS.isTeleporting = ARIS.isTeleporting or false -- Compatibility for KWRR Security
ARIS.tpTickCount = ARIS.tpTickCount or 0
ARIS.tpTickPlayer = ARIS.tpTickPlayer or nil
ARIS.tpTickArg = ARIS.tpTickArg or nil

-- OnServerCommand
function ARIS.teleportClientToCoordinate(args)
    if not args then return end
    ARIS.isTeleporting = true
    ARIS.tpTickPlayer = getPlayer()
    ARIS.tpTickArg = args
    Events.OnTick.Add(ARIS.tpStartTick)
end

-- OnServerCommand, minimize false positive for KWRR Security
function ARIS.teleportClientPre()
    ARIS.isTeleporting = true
end

function ARIS.tpResetTracker()
    ARIS.tpTickCount = 0
    ARIS.isTeleporting = false
    ARIS.tpTickPlayer = nil
    ARIS.tpTickArg = nil
end

-- Workaround to teleport for TimedActions
function ARIS.tpStartTick()
    if ARIS.tpTickCount >= 5 and ARIS.tpTickPlayer and ARIS.tpTickArg then
        ARIS.tpTickPlayer:setX(ARIS.tpTickArg.tpX)
        ARIS.tpTickPlayer:setLastX(ARIS.tpTickArg.tpX)
        ARIS.tpTickPlayer:setY(ARIS.tpTickArg.tpY)
        ARIS.tpTickPlayer:setLastY(ARIS.tpTickArg.tpY)
        ARIS.tpTickPlayer:setZ(ARIS.tpTickArg.tpZ)
        ARIS.tpTickPlayer:setLastZ(ARIS.tpTickArg.tpZ)
        Events.OnTick.Remove(ARIS.tpStartTick)
        ARIS.tpTickCount = 0
        if ARIS.tpTickArg.partID or ARIS.tpTickArg.seat then
            ARIS.tpTickArg.startTime = getTimestamp()
            Events.OnTick.Add(ARIS.tpPositionToVehicleTick)
        else
            local inRV = false
            if ARIS.isCoordinateInRvRegion(ARIS.tpTickArg.tpX, ARIS.tpTickArg.tpY) then
                inRV = true
            end
            sendClientCommand(ARIS.tpTickPlayer, "ARIS", "updateServerPlayerTeleportCompleted", { username = ARIS.tpTickPlayer:getUsername(), inRV = inRV })
            ARIS.tpResetTracker()
        end
    elseif ARIS.tpTickPlayer:getSquare() then
        ARIS.tpTickCount = ARIS.tpTickCount + 1
    end

    -- Extra check just incase some unknown reason it is empty
    if not ARIS.tpTickPlayer or not ARIS.tpTickArg then
        Events.OnTick.Remove(ARIS.tpStartTick)
        ARIS.tpResetTracker()
    end
end

-- When user teleported back, we need to find that vehicle to reposition the user
function ARIS.tpFindVehicle(vehicleID)
    local player = getPlayer()
    local vehicle = player:getNearVehicle() -- Try the closest
    local foundVehicle = false

    if vehicle then
        if ARIS.getVehicleID(vehicle) == vehicleID then
            foundVehicle = true
            return vehicle
        end
    end

    if not foundVehicle then
        local square = player:getSquare()
        if square then
            local cell = square:getCell()
            if cell then
                local vehicles = cell:getVehicles()
                if vehicles then
                    vehicles = vehicles:iterator()
                    if vehicles then
                        while vehicles:hasNext() do
                            local v = vehicles:next()
                            local tempId = ARIS.getVehicleID(v)
                            if tempId and tempId == vehicleID then
                                vehicle = v
                                foundVehicle = true
                                break
                            end
                        end
                    end
                end
            end
        end
    end

    if foundVehicle then
        return vehicle
    else
        return foundVehicle
    end
end

function ARIS.getTpPositionFromVehicle(vehicle, partSquare)
    local px = partSquare:getX()
    local py = partSquare:getY()
    local pz = partSquare:getZ()

    local cx = vehicle:getX()
    local cy = vehicle:getY()

    local dx = px - cx
    local dy = py - cy

    local stepX = 0
    local stepY = 0
    if math.abs(dx) >= math.abs(dy) then
        stepX = dx > 0 and 0.5 or -0.5
    else
        stepY = dy > 0 and 0.5 or -0.5
    end

    return px + stepX, py + stepY, pz
end

function ARIS.tpPositionToVehicleTick()
    if ARIS.tpTickCount >= 5 and ARIS.tpTickPlayer and ARIS.tpTickArg then
        local vehicle = ARIS.tpFindVehicle(ARIS.tpTickArg.VehicleID)
        local lastTick = false

        if vehicle then
            if ARIS.tpTickArg.seat then
                local seat = ARIS.tpTickArg.seat
                if vehicle:isSeatOccupied(seat) then
                    local seatParts = vehicle:getAllSeatParts()
                    seat = seatParts:size()
                    for i = 0, seatParts:size() - 1 do
                        if not vehicle:isSeatOccupied(i) then
                            seat = i
                            break
                        end
                    end
                    if seat ~= seatParts:size()  then
                        vehicle:enter(seat, ARIS.tpTickPlayer)
                        vehicle:setCharacterPosition(ARIS.tpTickPlayer, seat, "inside")
                        vehicle:transmitCharacterPosition(seat, "inside")
                    else
                        vehicle:setCharacterPosition(ARIS.tpTickPlayer, ARIS.tpTickArg.seat, "outside")
                        vehicle:transmitCharacterPosition(ARIS.tpTickArg.seat, "outside")
                    end
                else
                    vehicle:enter(seat, ARIS.tpTickPlayer)
                    vehicle:setCharacterPosition(ARIS.tpTickPlayer, seat, "inside")
                    vehicle:transmitCharacterPosition(seat, "inside")
                end
            end

            if ARIS.tpTickArg.partID then
                local part = vehicle:getPartById(ARIS.tpTickArg.partID)
                local isTeleported = false
                if part then
                    local partArea = part:getArea()
                    if partArea then
                        local tpX, tpY, tpZ = ARIS.getTpPositionFromVehicle(vehicle, vehicle:getSquareForArea(partArea))

                        local adjacentOffsets = {
                            {0, 0}, {1, 0}, {-1, 0}, {0, 1}, {0, -1},
                            {1, 1}, {-1, 1}, {1, -1}, {-1, -1}
                        }

                        for _, offset in ipairs(adjacentOffsets) do
                            local sq = getSquare(tpX + offset[1], tpY + offset[2], tpZ)
                            if sq and sq:canStand() then
                                ARIS.tpTickPlayer:setX(tpX + offset[1])
                                ARIS.tpTickPlayer:setLastX(tpX + offset[1])
                                ARIS.tpTickPlayer:setY(tpY + offset[2])
                                ARIS.tpTickPlayer:setLastY(tpY + offset[2])
                                ARIS.tpTickPlayer:setZ(tpZ)
                                ARIS.tpTickPlayer:setLastZ(tpZ)
                                isTeleported = true
                                break
                            end
                        end
                    end
                end

                if not isTeleported then
                    -- Drop outside seat if cannot find usable part area
                    local seatParts = vehicle:getAllSeatParts()
                    if seatParts then
                        local seat = seatParts:size() - 1

                        vehicle:setCharacterPosition(ARIS.tpTickPlayer, seat, "outside")
                        vehicle:transmitCharacterPosition(seat, "outside")
                    else
                        -- If all else fails, we just drop two squares from the vehicle
                        -- If still fail, just drop on the vehicle center
                        local vX = math.floor(vehicle:getX())
                        local vY = math.floor(vehicle:getY())
                        local vZ = math.floor(vehicle:getZ())

                        local adjacentOffsets = {
                            {2, 0}, {-2, 0}, {0, 2}, {0, -2},
                            {2, 2}, {-2, 2}, {2, -2}, {-2, -2}
                        }

                        for _, offset in ipairs(adjacentOffsets) do
                            local sq = getSquare(vX + offset[1], vY + offset[2], vZ)
                            if sq and sq:canStand() then
                                vX = vX + offset[1]
                                vY = vY + offset[2]
                                break
                            end
                        end

                        ARIS.tpTickPlayer:setX(vX)
                        ARIS.tpTickPlayer:setLastX(vX)
                        ARIS.tpTickPlayer:setY(vY)
                        ARIS.tpTickPlayer:setLastY(vY)
                        ARIS.tpTickPlayer:setZ(vZ)
                        ARIS.tpTickPlayer:setLastZ(vZ)
                    end
                end
            end

            lastTick = true
        else
            if getTimestamp() - ARIS.tpTickArg.startTime > 10 then
                lastTick = true
            else
                ARIS.tpTickCount = 0
            end
        end

        if lastTick then
            Events.OnTick.Remove(ARIS.tpPositionToVehicleTick)
            sendClientCommand(ARIS.tpTickPlayer, "ARIS", "updateServerPlayerTeleportCompleted", { username = ARIS.tpTickPlayer:getUsername(), inRV = false })
            if not vehicle then
                ARIS.tpTickPlayer:Say(getText("ContextMenu_ARIS_TeleportHaywire"))
            end
            ARIS.tpResetTracker()
        end
    elseif ARIS.tpTickPlayer:getSquare() then
        ARIS.tpTickCount = ARIS.tpTickCount + 1
    end
end

