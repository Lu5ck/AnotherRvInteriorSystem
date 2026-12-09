if isClient() and not isServer() then
	return
end

require "ARIS_Server"

ARIS.rvTimeoutCache = ARIS.rvTimeoutCache or nil

function ARIS.sortRvTimeoutCache()
	table.sort(ARIS.rvTimeoutCache, function(a, b) return a.expiryDateTime < b.expiryDateTime end)
end

function ARIS.getAVCSExpiryDateTime(vehicleID)
	if AVCS and AVCS.dbByVehicleSQLID then
		if AVCS.dbByVehicleSQLID[vehicleID] then
			local ownerPlayerID = AVCS.dbByVehicleSQLID[vehicleID].OwnerPlayerID
			if ownerPlayerID and AVCS.dbByPlayerID[ownerPlayerID] then
				local logonTime = AVCS.dbByPlayerID[ownerPlayerID].LastKnownLogonTime
				if logonTime then
					return logonTime + (SandboxVars.AVCS.ClaimTimeout * 60 * 60)
				end
			end
		end
	end
	return false
end

function ARIS.getExpiryDateTime(lotID)
	if lotID and ARIS.dbByLotID[lotID] then
		local baseDateTime = ARIS.dbByLotID[lotID].LastVisitedDateTime or ARIS.dbByLotID[lotID].AssignedDateTime
		local expiryDateTime = baseDateTime + (SandboxVars.ARIS.RvExpiry * 60 * 60)
		local vehicleID = ARIS.dbByLotID[lotID].VehicleID
		if vehicleID then
			local avcsExpiryDateTime = ARIS.getAVCSExpiryDateTime(vehicleID)
			if avcsExpiryDateTime then
				if avcsExpiryDateTime > expiryDateTime then
					expiryDateTime = avcsExpiryDateTime
				end
			end
		end
		return expiryDateTime
	end
	return false
end

function ARIS.buildRvTimeoutCache()
	local temp = {}
	for k, v in pairs(ARIS.dbByLotID) do
		local expiryDateTime = ARIS.getExpiryDateTime(k)
		table.insert(temp, {expiryDateTime = expiryDateTime, LotID = k})
	end

	ARIS.rvTimeoutCache = temp
	ARIS.sortRvTimeoutCache()
end

-- Typically for new links
function ARIS.addIntoTimeoutCache(lotID)
	if lotID and ARIS.dbByLotID[lotID] then
		local expiryDateTime = ARIS.getExpiryDateTime(lotID)
		table.insert(ARIS.rvTimeoutCache, {expiryDateTime = expiryDateTime, LotID = lotID})
	end
end

function ARIS.doExpiryTimeout()
	local varIndex = 1
	local needSort = false
	-- As we dealing with indexes, we want to control the index value as we increment to avoid removing wrong index
	while varIndex <= #ARIS.rvTimeoutCache do
		if getTimestamp() > ARIS.rvTimeoutCache[varIndex].expiryDateTime then
			local lotID = ARIS.rvTimeoutCache[varIndex].LotID
			if ARIS.dbByLotID[lotID] then
				-- Cache is not always up-to-date, validate the actual
				local expiryDateTime = ARIS.getExpiryDateTime(lotID)
				if getTimestamp() > expiryDateTime then
					ARIS.serverWriteLog("[" .. lotID .. "] has expired and released from vehicleid [" .. ARIS.dbByLotID[lotID].VehicleID .. "]")
					ARIS.unlinkLot(nil, { lotID = lotID })
					table.remove(ARIS.rvTimeoutCache, varIndex)
				else
					-- Update the expiry time
					ARIS.rvTimeoutCache[varIndex].expiryDateTime = expiryDateTime
					needSort = true
					varIndex = varIndex + 1
				end
			else
				-- Doesn't exist
				table.remove(ARIS.rvTimeoutCache, varIndex)
			end
		else
			-- Since sorted, assume everybody else has not expired
			break
		end
	end

	if needSort then
		ARIS.sortRvTimeoutCache()
	end
end

if isServer() then
	Events.EveryTenMinutes.Add(ARIS.doExpiryTimeout)
end