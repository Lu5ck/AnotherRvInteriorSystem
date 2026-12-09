-- Slightly modified from vanilla to work with Dashboard
require "TimedActions/ISBaseTimedAction"
ISARISConnectGenerator = ISBaseTimedAction:derive("ISARISConnectGenerator")

function ISARISConnectGenerator:isValid()
    if self.generator then
        return self.generator:getObjectIndex() ~= -1
    else
        return false
    end
end

function ISARISConnectGenerator:waitToStart()
    self.character:faceThisObject(self.faceObject)
    return self.character:shouldBeTurning()
end

function ISARISConnectGenerator:update()
end

function ISARISConnectGenerator:start()
end

function ISARISConnectGenerator:stop()
end

function ISARISConnectGenerator:perform()
    ISBaseTimedAction.perform(self)
end

function ISARISConnectGenerator:complete()
    self.generator:setConnected(true)
    return true
end

function ISARISConnectGenerator:getDuration()
    if self.character:isTimedActionInstant() then
        return 1
    end
    return 30
end

function ISARISConnectGenerator:new(character, faceObject, generator)
    local o = {}
    setmetatable(o, self)
    self.__index = self
    o.stopOnWalk = true
    o.stopOnRun = true
    o.character = character
    o.faceObject = faceObject
    o.generator = generator
    o.maxTime = o:getDuration()

    return o
end