-- Moves a rooftop water barrel to another square on the same floor of its RV room.
-- Started from the dashboard's Move Barrel cursor (ARIS_ISBarrelMoveCursor.lua).
-- The move itself happens in complete(), which runs on the server in multiplayer
-- (and locally in single player), the same way vanilla's ISOpenCloseLid swaps a barrel.

require "TimedActions/ISBaseTimedAction"
require "ARIS_Shared"

-- The lot room whose footprint contains world square x, y.
-- Returns lot, room, lotClass, roomIndex, or nil.
function ARIS.getLotRoomAt(x, y)
    for lotClass, lot in pairs(ARIS.lots) do
        if lot.rooms then
            for i, room in ipairs(lot.rooms) do
                if x >= room.sx and x <= room.ex and y >= room.sy and y <= room.ey then
                    return lot, room, lotClass, i
                end
            end
        end
    end
    return nil
end

-- A barrel can't share its square with a generator or with another fluid container.
function ARIS.isBarrelSpotBlocked(square, barrel)
    if square:getGenerator() then return true end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        if object and object ~= barrel then
            if instanceof(object, "IsoGenerator") or object:getFluidContainer() then
                return true
            end
        end
    end
    return false
end

-- Can this barrel move to x, y, z? Same floor, inside its own room, onto a square that has a
-- floor (the roof) and holds no generator or other barrel. room is optional (a cache).
function ARIS.canMoveBarrelTo(barrel, x, y, z, room)
    if not barrel or barrel:getObjectIndex() == -1 or not barrel:getFluidContainer() then return false end
    local from = barrel:getSquare()
    if not from then return false end
    if z ~= from:getZ() then return false end
    if x == from:getX() and y == from:getY() then return false end
    if not room then
        local _
        _, room = ARIS.getLotRoomAt(from:getX(), from:getY())
    end
    if not room then return false end
    if x < room.sx or x > room.ex or y < room.sy or y > room.ey then return false end
    local square = getCell():getGridSquare(x, y, z)
    if not square or not square:getFloor() then return false end
    return not ARIS.isBarrelSpotBlocked(square, barrel)
end

-- Server side (or single player): recreate the barrel on the target square with the same
-- entity, sprite, fluids, health and mod data, then remove the old one. The new barrel is
-- created first, so a failure leaves the original barrel and its water where they were.
function ARIS.moveBarrel(barrel, square)
    local from = barrel:getSquare()
    local script = barrel:getEntityScript()
    local sprite = barrel:getSprite()
    if not from or not square or not script or not sprite or not sprite:getName() then return nil end

    local moved = square:addWorkstationEntity(script:getName(), sprite:getName())
    if not moved then return nil end

    moved:setMaxHealth(barrel:getMaxHealth())
    moved:setHealth(barrel:getHealth())
    if barrel:hasComponent(ComponentType.FluidContainer) and moved:hasComponent(ComponentType.FluidContainer) then
        local fluids = barrel:getFluidContainer():copy()
        moved:getFluidContainer():copyFluidsFrom(fluids)
        FluidContainer.DisposeContainer(fluids)
    end
    local modData = moved:getModData()
    for k, v in pairs(barrel:getModData()) do
        modData[k] = v
    end

    from:transmitRemoveItemFromSquare(barrel)
    from:RemoveTileObject(barrel)

    moved:transmitModData()
    moved:sync()
    return moved
end

ISARISMoveBarrel = ISBaseTimedAction:derive("ISARISMoveBarrel")

function ISARISMoveBarrel:isValid()
    if not self.square then return false end
    return ARIS.canMoveBarrelTo(self.barrel, self.square:getX(), self.square:getY(), self.square:getZ())
end

function ISARISMoveBarrel:waitToStart()
    self.character:faceThisObject(self.faceObject)
    return self.character:shouldBeTurning()
end

function ISARISMoveBarrel:update()
    self.character:faceThisObject(self.faceObject)
    self.character:setMetabolicTarget(Metabolics.LightDomestic)
end

function ISARISMoveBarrel:start()
    self:setActionAnim("Loot")
    self.character:SetVariable("LootPosition", "High")
end

function ISARISMoveBarrel:stop()
    ISBaseTimedAction.stop(self)
end

function ISARISMoveBarrel:perform()
    -- needed to remove from queue / start next.
    ISBaseTimedAction.perform(self)
end

function ISARISMoveBarrel:complete()
    if not self:isValid() then return false end
    return ARIS.moveBarrel(self.barrel, self.square) ~= nil
end

function ISARISMoveBarrel:getDuration()
    if self.character:isTimedActionInstant() then
        return 1
    end
    return 60
end

function ISARISMoveBarrel:new(character, faceObject, barrel, square)
    local o = ISBaseTimedAction.new(self, character)
    o.stopOnWalk = true
    o.stopOnRun = true
    o.character = character
    o.faceObject = faceObject
    o.barrel = barrel
    o.square = square
    o.maxTime = o:getDuration()
    return o
end
