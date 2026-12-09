require "TimedActions/ISBaseTimedAction"
require "ISUI/ISLayoutManager"

ISARISDashboardInfoAction = ISBaseTimedAction:derive("ISARISDashboardInfoAction")

function ISARISDashboardInfoAction:isValid()
	return self.faceObject:getObjectIndex() ~= -1
end

function ISARISDashboardInfoAction:perform()
    if ARIS.ISRVInteriorDashboard.instance then
        ARIS.ISRVInteriorDashboard.instance:onClose()
        return
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local panel = ARIS.ISRVInteriorDashboard:new(sw / 2, sh / 2, self.character, self.faceObject)
    panel:initialise()
    panel:instantiate()
    panel:addToUIManager()
    panel:setVisible(true)
    ARIS.ISRVInteriorDashboard.instance = panel

	local joypadData = JoypadState.players[self.playerNum+1]
	if joypadData then
		joypadData.focus = ARIS.ISRVInteriorDashboard.instance
	end
	-- needed to remove from queue / start next.
	ISBaseTimedAction.perform(self)
end

function ISARISDashboardInfoAction:new(character, faceObject)
	local o = ISBaseTimedAction.new(self, character)
	o.maxTime = 0
	o.character = character
	o.playerNum = character:getPlayerNum()
	o.faceObject = faceObject
	return o
end
