-- Dashboard "Move Barrel" cursor.
-- Shows a 3x3 highlight on the player's floor: the squares a barrel one floor up can supply
-- through plumbing. The centre (where the barrel will stand, one floor up) is tinted a
-- different colour, and a ghost of the barrel is drawn on the roof above it.
-- Green = the barrel can go there, red = it can't (outside the room, no roof there, or a
-- generator / another barrel already on that roof square).
-- Click to move the barrel (ISARISMoveBarrel). Esc cancels, like any build cursor.

require "BuildingObjects/ISBuildingObject"

ISARISBarrelMoveCursor = ISBuildingObject:derive("ISARISBarrelMoveCursor")

ISARISBarrelMoveCursor.centerColor = { r = 0.45, g = 0.85, b = 1.0 } -- barrel square: light blue, beside the green area

function ISARISBarrelMoveCursor:isValid(square)
    if not square then return false end
    return ARIS.canMoveBarrelTo(self.barrel, square:getX(), square:getY(), self.barrelZ, self.room)
end

function ISARISBarrelMoveCursor:render(x, y, z, square)
    local valid = self:isValid(square)
    local good, bad = getCore():getGoodHighlitedColor(), getCore():getBadHighlitedColor()
    local floorZ = self.barrelZ - 1 -- the floor the plumbing serves: the player's floor in the RV
    local cursor = self:getFloorCursorSprite()

    for dx = -1, 1 do
        for dy = -1, 1 do
            if dx == 0 and dy == 0 then
                if valid then
                    cursor:RenderGhostTileColor(x, y, floorZ, ISARISBarrelMoveCursor.centerColor.r, ISARISBarrelMoveCursor.centerColor.g, ISARISBarrelMoveCursor.centerColor.b, 0.85)
                else
                    cursor:RenderGhostTileColor(x, y, floorZ, bad:getR(), bad:getG(), bad:getB(), 0.85)
                end
            else
                local c = valid and good or bad
                cursor:RenderGhostTileColor(x + dx, y + dy, floorZ, c:getR(), c:getG(), c:getB(), valid and 0.5 or 0.35)
            end
        end
    end

    -- the barrel itself, where it will stand on the roof
    if self.barrelSprite then
        if valid then
            self.barrelSprite:RenderGhostTileColor(x, y, self.barrelZ, 1, 1, 1, 0.6)
        else
            self.barrelSprite:RenderGhostTileColor(x, y, self.barrelZ, bad:getR(), bad:getG(), bad:getB(), 0.6)
        end
    end
end

function ISARISBarrelMoveCursor:tryBuild(x, y, z)
    if not ARIS.canMoveBarrelTo(self.barrel, x, y, self.barrelZ, self.room) then return end
    local target = getCell():getGridSquare(x, y, self.barrelZ)
    getCell():setDrag(nil, self.player)
    ISTimedActionQueue.add(ISARISMoveBarrel:new(self.character, self.faceObject, self.barrel, target))
end

-- a barrel has no facing to rotate
function ISARISBarrelMoveCursor:rotateKey(key)
end

function ISARISBarrelMoveCursor:rotateMouse(x, y)
end

function ISARISBarrelMoveCursor:new(character, faceObject, barrel)
    local o = {}
    setmetatable(o, self)
    self.__index = self
    o:init()
    local spriteName = barrel:getSprite() and barrel:getSprite():getName()
    o:setSprite(spriteName)
    o:setNorthSprite(spriteName)
    o.character = character
    o.player = character:getPlayerNum()
    o.faceObject = faceObject
    o.barrel = barrel
    o.barrelSprite = barrel:getSprite()
    o.barrelZ = barrel:getSquare():getZ()
    local _, room = ARIS.getLotRoomAt(barrel:getSquare():getX(), barrel:getSquare():getY())
    o.room = room
    o.noNeedHammer = true
    o.skipBuildAction = true
    o.dragNilAfterPlace = true
    return o
end
