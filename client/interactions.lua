-- Interactions on every lift near the player, declared through Z.interact: points in the world, or the target menu
-- when Config.Settings.vehiclelifts.interaction is "target". Each module adds the points it offers on every pass,
-- the one the player uses runs it. Nothing here runs while no lift stands
-- Metres from the player a point is marked; it can only be used within the point's own reach
local markerDistance = 6.0
local refreshInterval = 250
local idleInterval = 1000

---@type (fun(add: fun(point: LiftInteractionPoint), pedCoords: vector3))[]
local collectors = {}
---@type table<string, LiftInteractionPoint> @ The points offered on the last pass, by id
local offered = {}
---@type table<string, {coords: vector3, reach: number, label: string}> @ What each point's interaction was added with, by point id
local shown = {}
local pedCoords = vec3(0.0, 0.0, 0.0)
local running = false

-- Collectors run on every pass and add the points that can be used near the player right now
---@param collect fun(add: fun(point: LiftInteractionPoint), pedCoords: vector3)
function RegisterLiftInteractionPoints(collect)
    collectors[#collectors + 1] = collect
end

---@param point LiftInteractionPoint
local function addPoint(point)
    if (#(point.coords - pedCoords) > math.max(markerDistance, point.reach)) then return end

    offered[point.id] = point
end

---@return boolean offered
local function canOfferInteract()
    if (IsWorkingLift()) then return false end

    local ped = PlayerPedId()

    return not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false)
end

---@param pointId string
---@return string id
local function getInteractionId(pointId)
    return "point:" .. pointId
end

-- Runs the point as it is offered now, since its interaction is only added again when what it shows changed
---@param pointId string
---@return boolean? ran @ False when the point stopped applying, such as the car rolling off
local function usePoint(pointId)
    local point = offered[pointId]
    if (not point or not canOfferInteract()) then return end

    -- The option can still show for a moment after it stopped applying, and a refusal without words reads as broken
    if (not point.canInteract()) then
        Z.notify(point.getRefusal and point.getRefusal() or "actionUnavailable")

        return false
    end

    point.onSelect()
end

---@param point LiftInteractionPoint
local function addInteraction(point)
    local pointId = point.id

    Z.interact.add(getInteractionId(pointId), {
        coords = point.coords,
        reach = point.reach,
        showDistance = markerDistance,
        enabled = canOfferInteract,
        options = {
            {
                id = "use",
                label = point.label,
                onSelect = function()
                    return usePoint(pointId)
                end,
            },
        },
    })
end

---@return boolean nearby @ A point is offered, so the next pass comes at the full rate
local function refreshPoints()
    -- Emptied in place, as a new table set on the file local is old at once and only a full collector pass frees it
    for pointId in pairs(offered) do
        offered[pointId] = nil
    end

    if (canOfferInteract()) then
        pedCoords = GetEntityCoords(PlayerPedId())

        for i = 1, #collectors do
            collectors[i](addPoint, pedCoords)
        end
    end

    -- An interaction is only added again when what it shows changed, so a shown point keeps animating
    for pointId, point in pairs(offered) do
        local was = shown[pointId]

        if (not was or was.coords ~= point.coords or was.reach ~= point.reach or was.label ~= point.label) then
            shown[pointId] = {coords = point.coords, reach = point.reach, label = point.label}

            addInteraction(point)
        end
    end

    for pointId in pairs(shown) do
        if (not offered[pointId]) then
            shown[pointId] = nil

            Z.interact.remove(getInteractionId(pointId))
        end
    end

    return next(offered) ~= nil
end

Z.interact.configure({style = Config.Settings.vehiclelifts.interaction == "target" and "target" or "point"})

-- The target system is picked by zyke_lib once its loader finishes, so this is only asked after HasLoaderFinished
---@return boolean usesInterestPoints @ False when the target menu offers the lifts instead
function UsesLiftInterestPoints()
    return Z.interact.getSystem() ~= "target"
end

-- Offers the points for as long as a lift stands
---@param isStanding fun(): boolean
function RunLiftInteractionPoints(isStanding)
    if (running) then return end

    running = true

    CreateThread(function()
        while (not HasLoaderFinished) do Wait(100) end

        if (UsesLiftInterestPoints()) then
            while (isStanding()) do
                Wait(refreshPoints() and refreshInterval or idleInterval)
            end

            for pointId in pairs(shown) do
                shown[pointId] = nil

                Z.interact.remove(getInteractionId(pointId))
            end

            for pointId in pairs(offered) do
                offered[pointId] = nil
            end
        end

        running = false
    end)
end