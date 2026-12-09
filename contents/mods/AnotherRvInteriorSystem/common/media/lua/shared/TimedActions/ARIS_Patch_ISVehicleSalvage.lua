require "TimedActions/ISVehicleSalvage"
require "ARIS_Shared"

if ISVehicleSalvage and not ARIS.oISVehicleSalvage then
    ARIS.oISVehicleSalvage = ISVehicleSalvage.perform

    function ISVehicleSalvage:perform()
        local vehicleID = ARIS.getVehicleID(self.vehicle)
        if vehicleID and ARIS.dbByVehicleID[vehicleID] then
            if isClient() then
                sendClientCommand(self.character, "ARIS", "unlinkVehicle", { pzVehicleID = self.vehicle:getId() })
            else
                ARIS.unlinkVehicle(self.character, { vehicle = self.vehicle })
            end
        end
        
        ARIS.oISVehicleSalvage(self)
    end
end