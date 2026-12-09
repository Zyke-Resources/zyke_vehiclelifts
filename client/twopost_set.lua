-- A two-post lift's props and where each stands for a state of the lift: the posts and the floor plate
-- where the lift was put, the carriages as high as they have travelled, the arms swung and drawn out to
-- where they were set with a pad on each, wound up to meet the sill of the car it is under, and the
-- power unit's lowering handle held open while the carriages come down. Everything is in the lift
-- frame, see shared/lift.lua. Every size is the one the props are built at, in metres, and has to
-- follow a change made to the props
LiftSets = LiftSets or {}

---@class TwoPostSet: LiftSet
TwoPostSet = {}

LiftSets.twopost = TwoPostSet

TwoPostSet.models = {
    post = "zyke_vehiclelifts_twopost_post",
    carriage = "zyke_vehiclelifts_twopost_carriage",
    arm = "zyke_vehiclelifts_twopost_arm",
    ext = "zyke_vehiclelifts_twopost_arm_ext",
    pad = "zyke_vehiclelifts_twopost_pad",
    plate = "zyke_vehiclelifts_twopost_plate",
    power = "zyke_vehiclelifts_twopost_power",
    handle = "zyke_vehiclelifts_twopost_handle",
    release = "zyke_vehiclelifts_twopost_release",
}

-- The props people walk into and a car rolls over keep their collision
TwoPostSet.solid = {post = true, plate = true, power = true}
-- The most a pad's screw winds it up off its socket
local windMost = 0.10
-- How far the extension's top stands below the arm's, and the pad's socket on it above the arm's top
local extDrop = 0.010
local socketRise = 0.001
-- Where the power unit meets the right post's outer face, and in its own frame the turn axes of its
-- lowering handle, about its Y, and of the lock release lever, about its X
local powerAt = vec3(TwoPost.postX + 0.14, 0.0, 1.30)
local handleAt = vec3(0.10, 0.091, 0.0)
local releaseAt = vec3(0.03, -0.128, 0.19)
-- Degrees the handle is pushed down and the release lever pulled down while the carriages come down,
-- the most each one travels
local handleOpen = 35.0
local releaseOpen = 40.0
-- How far from the middle a car may stand to count as between the posts, across and along
local between = vec2(TwoPost.postX - 0.5, 2.0)

local postKeys, carriageKeys = {"post1", "post2"}, {"carriage1", "carriage2"}
local armKeys, extKeys, padKeys = {"arm1", "arm2", "arm3", "arm4"}, {"ext1", "ext2", "ext3", "ext4"}, {"pad1", "pad2", "pad3", "pad4"}

-- The car on a lift's pads as the pads are drawn: the way it faces, and how far each pad is wound up
-- to meet its sill as the car stands now, trimmed or not. Filled into kept, whose winds are only worked out
-- again for another record or a rotation the trim moved, as a travelling lift asks every frame
---@param lift ZykeVehicleLift
---@param car LiftCar
---@param now? integer @ Milliseconds on the server's game timer
---@param kept? LiftPads @ The table the lift was drawn with last
---@return LiftPads? pads @ Nil for a car its arms do not reach
function TwoPostSet.pads(lift, car, now, kept)
    local _, rotation, moving = GetLiftCarPose(car, now)
    local pads = kept or {yaw = 0.0, winds = {}, moving = false}

    pads.yaw = car.rotation.z - lift.heading
    pads.moving = moving

    if (pads.car == car and pads.lift == lift and pads.rotation == rotation) then return pads.reached and pads or nil end

    pads.car, pads.lift, pads.rotation = car, lift, rotation

    local corners = TwoPost.getCorners(lift, {coords = car.coords, rotation = rotation, points = car.points})
    pads.reached = corners ~= nil
    if (not corners) then return nil end

    local lowest = math.huge

    for arm = 1, TwoPost.arms do
        lowest = math.min(lowest, corners[arm].z)
    end

    for arm = 1, TwoPost.arms do
        pads.winds[arm] = math.min(windMost, corners[arm].z - lowest)
    end

    return pads
end

---@param pieces LiftPiece[]
---@param count integer @ The pieces filled so far
---@param key string
---@param model string
---@param at vector3
---@param yaw number
---@param pitch? number
---@param roll? number
---@param on? string @ The key of the piece it rides on
---@param rise? number @ Metres it stands above the carriages' travel, for a piece that goes up and down with them
---@return integer count
local function put(pieces, count, key, model, at, yaw, pitch, roll, on, rise)
    count += 1

    local piece = pieces[count] or {}
    piece.key, piece.model, piece.at, piece.yaw, piece.pitch, piece.roll, piece.on, piece.rise = key, model, at, yaw, pitch, roll, on, rise
    pieces[count] = piece

    return count
end

---@param travel number @ Metres the carriages stand up
---@param arms LiftArm[]
---@param pads? LiftPads @ The car on the pads, nil for none
---@param lowering boolean @ The carriages are on their way down
---@param out? LiftPiece[] @ Filled in place, as a travelling lift is drawn every frame
---@return LiftPiece[] pieces
function TwoPostSet.pieces(travel, arms, pads, lowering, out)
    local models = TwoPostSet.models
    local pieces = out or {}
    local count = 0

    for post = 1, 2 do
        local side = post == 1 and 1.0 or -1.0
        local yaw = post == 1 and 0.0 or 180.0

        count = put(pieces, count, postKeys[post], models.post, vec3(side * TwoPost.postX, 0.0, 0.0), yaw)
        count = put(pieces, count, carriageKeys[post], models.carriage, vec3(side * TwoPost.postX, 0.0, travel), yaw, nil, nil, nil, 0.0)
    end

    for arm = 1, TwoPost.arms do
        local pose = arms[arm] or TwoPost.parked
        local direction = TwoPost.getArmDirection(arm, pose.swing)
        local yaw = math.deg(math.atan(-direction.x, direction.y))
        local pivot = TwoPost.getPivot(arm)
        local pad = pivot + direction * pose.reach
        local wind = pads and pose.seated and pads.winds[arm] or 0.0
        local armRise = TwoPost.armTop
        local extRise = armRise - extDrop
        local padRise = armRise + socketRise + wind
        -- Each arm swings on the carriage of its own post
        local carriage = carriageKeys[pivot.x > 0.0 and 1 or 2]

        count = put(pieces, count, armKeys[arm], models.arm, vec3(pivot.x, pivot.y, travel + armRise), yaw, nil, nil, carriage, armRise)
        count = put(pieces, count, extKeys[arm], models.ext, vec3(pad.x, pad.y, travel + extRise), yaw, nil, nil, carriage, extRise)
        count = put(pieces, count, padKeys[arm], models.pad, vec3(pad.x, pad.y, travel + padRise), pads and pads.yaw or yaw, nil, nil, carriage, padRise)
    end

    count = put(pieces, count, "plate", models.plate, vec3(0.0, 0.0, 0.0), 0.0)
    count = put(pieces, count, "power", models.power, powerAt, 0.0)
    count = put(pieces, count, "handle", models.handle, powerAt + handleAt, 0.0, nil, lowering and handleOpen or 0.0)
    count = put(pieces, count, "release", models.release, powerAt + releaseAt, 0.0, lowering and releaseOpen or 0.0)

    for i = #pieces, count + 1, -1 do
        pieces[i] = nil
    end

    return pieces
end

---@param point vector3 @ Lift frame, the middle of a car
---@return boolean between @ The car stands between the posts
function TwoPostSet.isBetween(point)
    return math.abs(point.x) <= between.x and math.abs(point.y) <= between.y
end