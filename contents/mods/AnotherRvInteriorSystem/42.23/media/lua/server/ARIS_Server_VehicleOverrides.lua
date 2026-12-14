-- The Vehicle Manager's overrides of which room type (lot class) each vehicle uses.
--
-- They are kept in the global ModData table "ARIS.vehicleOverrides" (ARIS.vehicleOverrides),
-- saved with the world, and in ARIS_VehicleOverrides.json in this mod's storage folder,
-- Zomboid/mod_storage/anotherrvinteriorsystem/, rewritten after every change. When the
-- world loads, the file replaces whatever the world holds, so the choices outlive the
-- world: a server wipe, or a new single player game. Edit the file only while the game or
-- server isn't running.
--
-- 42.23 version of this file. From 42.23 each mod has its own storage folder
-- (getModStorage) in place of the shared Zomboid/Lua. While the file isn't in mod storage
-- yet, the game reads it from Zomboid/Lua instead, so the first start on 42.23 loads the
-- file 42.22 wrote and writes it to mod storage, which is used from then on. The old file
-- stays in Zomboid/Lua, unused.
--
-- The file is used wherever ARIS.usesVehicleOverridesFile() says: single player and
-- servers. This file doesn't run on a client connected to a server; that client is sent
-- the whole table by the server whenever it changes.
--
-- File format:
-- {
--     "version": 1,
--     "about": "...",
--     "vehicles": {
--         "Base.Van": "3x4normal",      <- use this room type
--         "Base.StepVan": false         <- no RV interior
--     }
-- }

if not ARIS.usesVehicleOverridesFile() then
    return
end

require "ARIS_Server"

ARIS.vehicleOverridesFileVersion = 1
ARIS.vehicleOverridesFileName = "ARIS_VehicleOverrides.json"
-- Where the game keeps this mod's storage, for log messages
ARIS.vehicleOverridesFileFolder = "Zomboid/mod_storage/anotherrvinteriorsystem"
ARIS.vehicleOverridesFileAbout = "Another RV Interior System, Vehicle Manager: which room type each vehicle uses"
    .. " (false = no RV interior). Read when the world loads, in single player or on a server, where it"
    .. " replaces the world's copy, and rewritten after every change. Edit it only while the game isn't running."

---------------------------------------------------------------------------------------
-- JSON
---------------------------------------------------------------------------------------

function ARIS.jsonEncodeString(s)
    s = s:gsub("\\", "\\\\"):gsub("\"", "\\\""):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")
    return "\"" .. s .. "\""
end

ARIS.jsonWhitespace = { [" "] = true, ["\t"] = true, ["\r"] = true, ["\n"] = true }
ARIS.jsonEscapes = { ["\""] = "\"", ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

function ARIS.jsonSkipSpace(text, pos)
    while ARIS.jsonWhitespace[text:sub(pos, pos)] do pos = pos + 1 end
    return pos
end

function ARIS.jsonParseString(text, pos)
    local parts = {}
    pos = pos + 1
    while true do
        local c = text:sub(pos, pos)
        if c == "" then return nil, nil, "unfinished string" end
        if c == "\"" then return table.concat(parts), pos + 1 end
        if c == "\\" then
            local e = text:sub(pos + 1, pos + 1)
            if e == "u" then
                local code = tonumber(text:sub(pos + 2, pos + 5), 16)
                if not code then return nil, nil, "bad \\u escape at " .. pos end
                table.insert(parts, code < 128 and string.char(code) or "?")
                pos = pos + 6
            elseif ARIS.jsonEscapes[e] then
                table.insert(parts, ARIS.jsonEscapes[e])
                pos = pos + 2
            else
                return nil, nil, "bad escape at " .. pos
            end
        else
            table.insert(parts, c)
            pos = pos + 1
        end
    end
end

ARIS.jsonNumberChars = { ["-"] = true, ["+"] = true, ["."] = true, e = true, E = true }

function ARIS.jsonParseNumber(text, pos)
    local start = pos
    while true do
        local c = text:sub(pos, pos)
        if c ~= "" and (ARIS.jsonNumberChars[c] or (c >= "0" and c <= "9")) then
            pos = pos + 1
        else
            break
        end
    end
    local n = tonumber(text:sub(start, pos - 1))
    if not n then return nil, nil, "bad number at " .. start end
    return n, pos
end

function ARIS.jsonParseObject(text, pos)
    local result = {}
    pos = ARIS.jsonSkipSpace(text, pos + 1)
    if text:sub(pos, pos) == "}" then return result, pos + 1 end
    while true do
        if text:sub(pos, pos) ~= "\"" then return nil, nil, "expected a name at " .. pos end
        local key, err
        key, pos, err = ARIS.jsonParseString(text, pos)
        if err then return nil, nil, err end
        pos = ARIS.jsonSkipSpace(text, pos)
        if text:sub(pos, pos) ~= ":" then return nil, nil, "expected ':' at " .. pos end
        local value
        value, pos, err = ARIS.jsonParseValue(text, ARIS.jsonSkipSpace(text, pos + 1))
        if err then return nil, nil, err end
        result[key] = value
        pos = ARIS.jsonSkipSpace(text, pos)
        local c = text:sub(pos, pos)
        if c == "}" then return result, pos + 1 end
        if c ~= "," then return nil, nil, "expected ',' or '}' at " .. pos end
        pos = ARIS.jsonSkipSpace(text, pos + 1)
    end
end

function ARIS.jsonParseArray(text, pos)
    local result = {}
    local count = 0
    pos = ARIS.jsonSkipSpace(text, pos + 1)
    if text:sub(pos, pos) == "]" then return result, pos + 1 end
    while true do
        local value, err
        value, pos, err = ARIS.jsonParseValue(text, pos)
        if err then return nil, nil, err end
        -- Counted, not table.insert: a null leaves a gap instead of moving later items up
        count = count + 1
        result[count] = value
        pos = ARIS.jsonSkipSpace(text, pos)
        local c = text:sub(pos, pos)
        if c == "]" then return result, pos + 1 end
        if c ~= "," then return nil, nil, "expected ',' or ']' at " .. pos end
        pos = ARIS.jsonSkipSpace(text, pos + 1)
    end
end

-- Reads one JSON value starting at pos. Returns value, next position; or nil, nil, error.
-- null reads as nil, so an object member set to null is left out.
function ARIS.jsonParseValue(text, pos)
    local c = text:sub(pos, pos)
    if c == "{" then return ARIS.jsonParseObject(text, pos) end
    if c == "[" then return ARIS.jsonParseArray(text, pos) end
    if c == "\"" then return ARIS.jsonParseString(text, pos) end
    if text:sub(pos, pos + 3) == "true" then return true, pos + 4 end
    if text:sub(pos, pos + 4) == "false" then return false, pos + 5 end
    if text:sub(pos, pos + 3) == "null" then return nil, pos + 4 end
    if c == "-" or (c >= "0" and c <= "9") then return ARIS.jsonParseNumber(text, pos) end
    if c == "" then return nil, nil, "unexpected end of file" end
    return nil, nil, "unexpected '" .. c .. "' at " .. pos
end

-- Returns the decoded value, or nil and an error message
function ARIS.decodeJson(text)
    local value, pos, err = ARIS.jsonParseValue(text, ARIS.jsonSkipSpace(text, 1))
    if err then return nil, err end
    pos = ARIS.jsonSkipSpace(text, pos)
    if pos <= #text then return nil, "unexpected text after the end at " .. pos end
    return value
end

---------------------------------------------------------------------------------------
-- File
---------------------------------------------------------------------------------------

-- Another mod can return a different name
function ARIS.getVehicleOverridesFileName()
    return ARIS.vehicleOverridesFileName
end

function ARIS.getVehicleOverridesFilePath(fileName)
    return ARIS.vehicleOverridesFileFolder .. "/" .. (fileName or ARIS.getVehicleOverridesFileName())
end

-- This mod's storage folder, or nil (logged) if the game won't give it
function ARIS.getVehicleOverridesStorage()
    local ok, storage = pcall(getModStorage)
    if ok and storage then
        return storage
    end
    ARIS.serverWriteLog("Vehicle Manager: no mod storage (" .. tostring(storage) .. ")")
    return nil
end

function ARIS.encodeVehicleOverrides(overrides)
    local names = {}
    for vehicle, _ in pairs(overrides) do
        table.insert(names, vehicle)
    end
    table.sort(names)
    local lines = {
        "{",
        "    \"version\": " .. ARIS.vehicleOverridesFileVersion .. ",",
        "    \"about\": " .. ARIS.jsonEncodeString(ARIS.vehicleOverridesFileAbout) .. ",",
        "    \"vehicles\": {",
    }
    for i, vehicle in ipairs(names) do
        local value = overrides[vehicle]
        local text = value == false and "false" or ARIS.jsonEncodeString(tostring(value))
        table.insert(lines, "        " .. ARIS.jsonEncodeString(vehicle) .. ": " .. text .. (i < #names and "," or ""))
    end
    table.insert(lines, "    }")
    table.insert(lines, "}")
    return table.concat(lines, "\n") .. "\n"
end

-- Returns the overrides read from a file's text, or nil and why it can't be read.
-- Entries that aren't vehicle = "room type" or vehicle = false are left out and listed.
function ARIS.decodeVehicleOverrides(text)
    local data, err = ARIS.decodeJson(text)
    if data == nil then return nil, err or "empty file" end
    if type(data) ~= "table" or type(data.vehicles) ~= "table" then
        return nil, "no \"vehicles\" object"
    end
    local overrides, skipped = {}, {}
    for vehicle, value in pairs(data.vehicles) do
        if type(vehicle) == "string" and vehicle ~= "" and (value == false or (type(value) == "string" and value ~= "")) then
            overrides[vehicle] = value
        else
            table.insert(skipped, tostring(vehicle))
        end
    end
    table.sort(skipped)
    return overrides, nil, skipped
end

-- Mod storage, or the file 42.22 left in Zomboid/Lua while mod storage has none
function ARIS.readTextFile(fileName)
    local storage = ARIS.getVehicleOverridesStorage()
    local reader = storage and storage:reader(fileName)
    if not reader then return nil end
    local lines = {}
    while true do
        local line = reader:readLine()
        if not line then break end
        table.insert(lines, line)
    end
    reader:close()
    return table.concat(lines, "\n")
end

function ARIS.writeTextFile(fileName, text)
    local storage = ARIS.getVehicleOverridesStorage()
    local writer = storage and storage:writer(fileName)
    if not writer then return false end
    writer:write(text)
    writer:close()
    return true
end

function ARIS.writeVehicleOverridesFile()
    local fileName = ARIS.getVehicleOverridesFileName()
    if not ARIS.writeTextFile(fileName, ARIS.encodeVehicleOverrides(ARIS.vehicleOverrides)) then
        ARIS.serverWriteLog("Vehicle Manager: could not write " .. ARIS.getVehicleOverridesFilePath(fileName))
    end
end

---------------------------------------------------------------------------------------
-- Load and save
---------------------------------------------------------------------------------------

function ARIS.replaceTableContents(target, source)
    local keys = {}
    for k, _ in pairs(target) do table.insert(keys, k) end
    for _, k in ipairs(keys) do target[k] = nil end
    for k, v in pairs(source) do target[k] = v end
end

-- OnInitGlobalModData: the world's overrides, replaced by the file's
function ARIS.loadVehicleOverrides()
    local stored = ModData.getOrCreate("ARIS.vehicleOverrides")
    local fileName = ARIS.getVehicleOverridesFileName()
    local text = ARIS.readTextFile(fileName)
    if text then
        local overrides, err, skipped = ARIS.decodeVehicleOverrides(text)
        if overrides then
            ARIS.replaceTableContents(stored, overrides)
            local count = 0
            for _, _ in pairs(stored) do count = count + 1 end
            ARIS.serverWriteLog("Vehicle Manager: loaded " .. count .. " vehicle(s) from " .. ARIS.getVehicleOverridesFilePath(fileName))
            if #skipped > 0 then
                ARIS.serverWriteLog("Vehicle Manager: ignored entries that aren't a room type or false: " .. table.concat(skipped, ", "))
            end
        else
            -- Keep the world's copy, set the unreadable file aside and write a good one
            local backup = fileName:gsub("%.json$", "") .. "_unreadable_" .. getTimestamp() .. ".json"
            ARIS.writeTextFile(backup, text)
            ARIS.serverWriteLog("Vehicle Manager: could not read " .. ARIS.getVehicleOverridesFilePath(fileName) .. " (" .. tostring(err)
                .. "). Kept the world's copy; the file's text was saved as " .. ARIS.getVehicleOverridesFilePath(backup))
        end
    end
    ModData.add("ARIS.vehicleOverrides", stored)
    ARIS.applyVehicleOverrides(stored)

    -- Creates the file on first start, rewrites it in the current format otherwise
    ARIS.writeVehicleOverridesFile()
    local unknown = {}
    for vehicle, lotClass in pairs(stored) do
        if lotClass and not (ARIS.lots[lotClass] and ARIS.lots[lotClass].rooms) then
            table.insert(unknown, vehicle .. " = " .. lotClass)
        end
    end
    if #unknown > 0 then
        table.sort(unknown)
        ARIS.serverWriteLog("Vehicle Manager: room types no loaded map provides: " .. table.concat(unknown, ", "))
    end
end

-- After every change: the world, this game's vehicle list, the file and, on a server,
-- every client
function ARIS.saveVehicleOverrides()
    ModData.add("ARIS.vehicleOverrides", ARIS.vehicleOverrides)
    ARIS.applyVehicleOverrides(ARIS.vehicleOverrides)
    if isServer() then
        ModData.transmit("ARIS.vehicleOverrides")
    end
    ARIS.writeVehicleOverridesFile()
end

function ARIS.describeVehicleOverride(lotClass)
    if lotClass == nil then return "default" end
    if lotClass == false then return "no RV interior" end
    return lotClass
end

function ARIS.getLogName(playerObj)
    return playerObj and playerObj:getUsername() or "server"
end

-- OnClientCommand. args.vehicle is a vehicle script's full name; args.action is
--   "set"     use room type args.lotClass
--   "none"    no RV interior
--   "default" remove the override, back to the map mod's room type
function ARIS.setVehicleOverride(playerObj, args)
    if type(args) ~= "table" or type(args.vehicle) ~= "string" or args.vehicle == "" then return end
    local vehicle = args.vehicle
    local previous = ARIS.vehicleOverrides[vehicle]
    local loaded = ARIS.getVehicleScriptSet()[vehicle] ~= nil
    local value

    if args.action == "set" then
        local lot = type(args.lotClass) == "string" and ARIS.lots[args.lotClass]
        if not loaded or not lot or not lot.rooms or #lot.rooms == 0 then return end
        value = args.lotClass
    elseif args.action == "none" then
        if not loaded then return end
        value = false
    elseif args.action == "default" then
        if previous == nil then return end
        value = nil
    else
        return
    end
    if value == previous then return end

    ARIS.vehicleOverrides[vehicle] = value
    ARIS.saveVehicleOverrides()
    ARIS.serverWriteLog("Vehicle Manager: " .. ARIS.getLogName(playerObj) .. " set " .. vehicle .. " from "
        .. ARIS.describeVehicleOverride(previous) .. " to " .. ARIS.describeVehicleOverride(value))
end

-- OnClientCommand: removes every override
function ARIS.resetVehicleOverrides(playerObj, args)
    local count = 0
    for _, _ in pairs(ARIS.vehicleOverrides) do count = count + 1 end
    if count == 0 then return end
    ARIS.replaceTableContents(ARIS.vehicleOverrides, {})
    ARIS.saveVehicleOverrides()
    ARIS.serverWriteLog("Vehicle Manager: " .. ARIS.getLogName(playerObj) .. " removed all " .. count .. " override(s)")
end

Events.OnInitGlobalModData.Add(ARIS.loadVehicleOverrides)
