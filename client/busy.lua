-- What other resources tell the lifts about the player, so the power unit and the arms are not offered. A check
-- costs its resource a function reference call and can error or stop at any time, so it is called guarded
---@type table<string, LiftBusyEntry>
local checks = {}

-- The resource that set each, by "resource:name"
---@type table<string, string>
local flags = {}

-- State bag keys that keep a car from the arms, by "resource:key"
---@type table<string, {resource: string, key: string}>
local carKeys = {}
-- Each key once, read for every car asked about
---@type string[]
local carKeyList = {}

-- Functions crossing an export arrive as callable funcref tables
---@param value function | table
---@return boolean callable
local function isCallable(value)
    if (type(value) == "function") then return true end

    local mt = type(value) == "table" and getmetatable(value)

    return type(mt) == "table" and mt.__call ~= nil
end

-- Bag reads and checks allocate, so an offer reuses their answer this long
local answerMs = 1000

-- By car, 0 for the power unit
---@type table<integer, boolean>
local answers = {}
---@type table<integer, integer> @ Game timer of each answer
local answeredAt = {}

local function listCarKeys()
    local seen = {}

    carKeyList = {}

    for _, entry in pairs(carKeys) do
        if (not seen[entry.key]) then
            seen[entry.key] = true
            carKeyList[#carKeyList + 1] = entry.key
        end
    end
end

---@param vehicle? integer
---@return boolean asked @ Only flags count, so the answer needs no bag read or check
local function needsAsking(vehicle)
    return next(checks) ~= nil or (vehicle ~= nil and carKeyList[1] ~= nil)
end

---@param vehicle? integer
---@return boolean keyed
local function isCarKeyed(vehicle)
    if (not vehicle or not carKeyList[1] or not NetworkGetEntityIsNetworked(vehicle)) then return false end

    -- Read by the bag's name, as Entity(vehicle).state makes a new proxy on every call
    local bag = ("entity:%d"):format(NetworkGetNetworkIdFromEntity(vehicle))

    for i = 1, #carKeyList do
        if (GetStateBagValue(bag, carKeyList[i]) ~= nil) then return true end
    end

    return false
end

---@param vehicle? integer
---@return boolean busy
local function askChecks(vehicle)
    for _, entry in pairs(checks) do
        local ok, answer = pcall(entry.isBusy, vehicle)

        if (not ok) then
            Z.debug("Lift busy check failed", entry.resource, entry.name, answer)
        elseif (answer == true) then
            return true
        end
    end

    return false
end

-- Reads the bags and asks every check now, for a player about to start something, with the reason to tell them
---@param vehicle? integer @ The car the arms would be set under, nil for the power unit
---@return string? refusal @ Locale key, nil when the player is free
function GetBusyRefusal(vehicle)
    if (next(flags)) then return "liftPlayerBusy" end
    if (not needsAsking(vehicle)) then return nil end

    local refusal = isCarKeyed(vehicle) and "liftCarHeld" or (askChecks(vehicle) and "liftPlayerBusy" or nil)
    local key = vehicle or 0
    local now = GetGameTimer()
    local at = answeredAt[key]

    -- Cars come and go, so each fresh answer clears those nobody reused, at most once a second for each car
    if (not at or now - at >= answerMs) then
        for oldKey, oldAt in pairs(answeredAt) do
            if (now - oldAt >= answerMs) then
                answeredAt[oldKey] = nil
                answers[oldKey] = nil
            end
        end
    end

    answers[key] = refusal ~= nil
    answeredAt[key] = now

    return refusal
end

-- A car that is gone leaves no answer behind
---@param vehicle integer
function ForgetBusyAnswer(vehicle)
    answers[vehicle], answeredAt[vehicle] = nil, nil
end

-- Reads the bags and asks every check now, for a player about to start something
---@param vehicle? integer @ The car the arms would be set under, nil for the power unit
---@return boolean busy
function IsPlayerBusyNow(vehicle)
    return GetBusyRefusal(vehicle) ~= nil
end

-- Flags as they stand, and the bag reads and checks of the last second, for what only offers an option; an
-- option may show or go up to a second late
---@param vehicle? integer @ The car the arms would be set under, nil for the power unit
---@return boolean busy
function IsPlayerBusy(vehicle)
    if (next(flags)) then return true end
    if (not needsAsking(vehicle)) then return false end

    local key = vehicle or 0
    local at = answeredAt[key]
    if (at and GetGameTimer() - at < answerMs) then return answers[key] end

    return IsPlayerBusyNow(vehicle)
end

-- Registering again under the same name replaces the earlier check
---@param name string @ Unique within the registering resource
---@param isBusy fun(vehicle?: integer): boolean
---@return boolean registered
exports("RegisterBusyCheck", function(name, isBusy)
    if (type(name) ~= "string" or name == "" or not isCallable(isBusy)) then return false end

    local resource = GetInvokingResource() or ResName
    checks[resource .. ":" .. name] = {resource = resource, name = name, isBusy = isBusy}

    return true
end)

---@param name string
---@return boolean removed
exports("RemoveBusyCheck", function(name)
    local key = (GetInvokingResource() or ResName) .. ":" .. tostring(name)
    if (not checks[key]) then return false end

    checks[key] = nil

    return true
end)

-- The player is busy while any resource holds a flag, under any name
---@param name string @ Unique within the calling resource
---@param busy boolean
---@return boolean set
exports("SetBusy", function(name, busy)
    if (type(name) ~= "string" or name == "") then return false end

    local resource = GetInvokingResource() or ResName
    flags[resource .. ":" .. name] = busy == true and resource or nil

    return true
end)

---@param key string @ A state bag key on the car
---@return boolean registered
exports("RegisterBusyVehicleKey", function(key)
    if (type(key) ~= "string" or key == "") then return false end

    local resource = GetInvokingResource() or ResName
    carKeys[resource .. ":" .. key] = {resource = resource, key = key}

    listCarKeys()

    return true
end)

---@param key string
---@return boolean removed
exports("RemoveBusyVehicleKey", function(key)
    local entryKey = (GetInvokingResource() or ResName) .. ":" .. tostring(key)
    if (not carKeys[entryKey]) then return false end

    carKeys[entryKey] = nil

    listCarKeys()

    return true
end)

-- A stopped resource's function references can no longer be called, and its flags and keys would never clear
---@param resource string
AddEventHandler("onResourceStop", function(resource)
    for key, entry in pairs(checks) do
        if (entry.resource == resource) then checks[key] = nil end
    end

    for key, owner in pairs(flags) do
        if (owner == resource) then flags[key] = nil end
    end

    for key, entry in pairs(carKeys) do
        if (entry.resource == resource) then carKeys[key] = nil end
    end

    listCarKeys()
end)