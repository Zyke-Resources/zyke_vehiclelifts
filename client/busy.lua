-- What other resources tell the lifts about the player: busy with something of their own, so the
-- power unit and the arms are not offered. A check lives in another resource, which can error or stop
-- at any time, so it is called guarded, and it goes when that resource stops
---@type table<string, LiftBusyEntry>
local checks = {}

-- Functions crossing an export arrive as callable funcref tables
---@param value function | table
---@return boolean callable
local function isCallable(value)
    if (type(value) == "function") then return true end

    local mt = type(value) == "table" and getmetatable(value)

    return type(mt) == "table" and mt.__call ~= nil
end

-- Each call allocates in the check's resource, so offering an option reuses an answer this long
local answerMs = 1000

-- By car, 0 for the power unit
---@type table<integer, boolean>
local answers = {}
---@type table<integer, integer> @ Game timer of each answer
local answeredAt = {}

-- Asks every check now, for a player about to start something
---@param vehicle? integer @ The car the arms would be set under, nil for the power unit
---@return boolean busy
function IsPlayerBusyNow(vehicle)
    local busy = false

    for _, entry in pairs(checks) do
        local ok, answer = pcall(entry.isBusy, vehicle)

        if (not ok) then
            Z.debug("Lift busy check failed", entry.resource, entry.name, answer)
        elseif (answer == true) then
            busy = true

            break
        end
    end

    local key = vehicle or 0
    local now = GetGameTimer()

    -- Cars come and go, so a new one clears the answers nobody reused
    if (not answeredAt[key]) then
        for oldKey, at in pairs(answeredAt) do
            if (now - at >= answerMs) then
                answeredAt[oldKey] = nil
                answers[oldKey] = nil
            end
        end
    end

    answers[key] = busy
    answeredAt[key] = now

    return busy
end

-- The answer of the last second, for what only offers an option; an option may show or go up to a second late
---@param vehicle? integer @ The car the arms would be set under, nil for the power unit
---@return boolean busy
function IsPlayerBusy(vehicle)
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

-- A stopped resource's function references can no longer be called
---@param resource string
AddEventHandler("onResourceStop", function(resource)
    for key, entry in pairs(checks) do
        if (entry.resource == resource) then checks[key] = nil end
    end
end)