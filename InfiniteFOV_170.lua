--// Services
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

--// Settings
local MIN_FOV = 70
local MAX_FOV = 170
local ENGINE_MAX_FOV = 120
local MAX_SAFE_FOV = 179
local STEP = 5
local MAX_ZOOM_DISTANCE = math.huge

--// Sway settings
local SWAY_ENABLED = true
local TURN_SWAY_AMOUNT = 0.08
local STRAFE_SWAY_ANGLE = math.rad(2.5)
local MAX_SWAY_ANGLE = math.rad(6)
local SWAY_SMOOTHNESS = 10

local PRE_RENDER_BIND = "InfiniteFOV_Restore"
local POST_RENDER_BIND = "InfiniteFOV_Apply"

--// State
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local currentFOV = math.clamp(camera and camera.FieldOfView or MIN_FOV, MIN_FOV, MAX_FOV)
local fovConn
local lastUnscaledCFrame
local lastModifiedCFrame
local prevLookXZ
local currentRoll = 0

local function getTargetEngineFOV()
    return math.clamp(currentFOV, 1, ENGINE_MAX_FOV)
end

local function applyEngineFOV()
    if not camera then
        return
    end

    local targetEngineFOV = getTargetEngineFOV()
    if math.abs(camera.FieldOfView - targetEngineFOV) > 1e-4 then
        camera.FieldOfView = targetEngineFOV
    end
end

local function restoreCameraCFrame(targetCamera)
    if targetCamera and lastModifiedCFrame and targetCamera.CFrame == lastModifiedCFrame then
        targetCamera.CFrame = lastUnscaledCFrame
    end
    lastUnscaledCFrame = nil
    lastModifiedCFrame = nil
end

local function getStrafeSway(unscaledCFrame)
    if not player then
        return 0
    end

    local character = player.Character
    if not character then
        return 0
    end

    local rootPart = character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not rootPart or not rootPart:IsA("BasePart") or not humanoid then
        return 0
    end

    local walkSpeed = math.max(humanoid.WalkSpeed, 1)
    local strafeSpeed = rootPart.AssemblyLinearVelocity:Dot(unscaledCFrame.RightVector)
    local strafeRatio = math.clamp(strafeSpeed / walkSpeed, -1, 1)
    return -strafeRatio * STRAFE_SWAY_ANGLE
end

local function updateSwayRoll(unscaledCFrame, dt)
    if not SWAY_ENABLED then
        currentRoll = 0
        prevLookXZ = nil
        return 0
    end

    local look = unscaledCFrame.LookVector
    local lookXZ = Vector3.new(look.X, 0, look.Z)
    local yawRate = 0

    if lookXZ.Magnitude > 1e-4 then
        lookXZ = lookXZ.Unit
        if prevLookXZ and dt > 0 then
            local crossY = prevLookXZ:Cross(lookXZ).Y
            local dot = math.clamp(prevLookXZ:Dot(lookXZ), -1, 1)
            local yawDelta = math.atan2(crossY, dot)
            yawRate = yawDelta / math.max(dt, 1 / 240)
        end
        prevLookXZ = lookXZ
    else
        prevLookXZ = nil
    end

    local turnTarget = math.clamp(yawRate * TURN_SWAY_AMOUNT, -MAX_SWAY_ANGLE, MAX_SWAY_ANGLE)
    local strafeTarget = getStrafeSway(unscaledCFrame)
    local targetRoll = math.clamp(turnTarget + strafeTarget, -MAX_SWAY_ANGLE, MAX_SWAY_ANGLE)

    local alpha = 1 - math.exp(-SWAY_SMOOTHNESS * math.min(dt, 0.1))
    currentRoll = currentRoll + (targetRoll - currentRoll) * alpha
    return currentRoll
end

local function bindCamera(newCamera)
    if fovConn then
        fovConn:Disconnect()
        fovConn = nil
    end

    restoreCameraCFrame(camera)

    camera = newCamera
    prevLookXZ = nil
    currentRoll = 0

    if not camera then
        return
    end

    applyEngineFOV()

    fovConn = camera:GetPropertyChangedSignal("FieldOfView"):Connect(function()
        applyEngineFOV()
    end)
end

--// Mouse wheel zoom
UserInputService.InputChanged:Connect(function(input, processed)
    if processed then
        return
    end

    if input.UserInputType == Enum.UserInputType.MouseWheel then
        currentFOV = math.clamp(
            currentFOV - (input.Position.Z * STEP),
            MIN_FOV,
            MAX_FOV
        )

        applyEngineFOV()
    end
end)

--// Restore unscaled CFrame before CameraModule runs so it reads an orthonormal matrix
RunService:BindToRenderStep(PRE_RENDER_BIND, Enum.RenderPriority.Camera.Value - 1, function()
    restoreCameraCFrame(camera)
end)

--// Apply camera sway and extend FOV past Roblox's 120-degree FieldOfView cap
RunService:BindToRenderStep(POST_RENDER_BIND, Enum.RenderPriority.Camera.Value + 1, function(dt)
    if not camera then
        return
    end

    applyEngineFOV()

    local unscaled = camera.CFrame
    local roll = updateSwayRoll(unscaled, dt)
    local needsScale = currentFOV > ENGINE_MAX_FOV
    local needsSway = math.abs(roll) > 1e-5

    if not needsSway and not needsScale then
        return
    end

    local modified = unscaled
    if needsSway then
        modified = modified * CFrame.Angles(0, 0, roll)
    end
    if needsScale then
        local effectiveFOV = math.min(currentFOV, MAX_SAFE_FOV)
        local scale = math.tan(math.rad(effectiveFOV * 0.5)) / math.tan(math.rad(ENGINE_MAX_FOV * 0.5))
        modified = modified * CFrame.new(0, 0, 0, scale, 0, 0, 0, scale, 0, 0, 0, 1)
    end

    lastUnscaledCFrame = unscaled
    lastModifiedCFrame = modified
    camera.CFrame = modified
end)

--// Unlock infinite camera zoom-out distance
if player then
    local updatingMaxZoom = false
    local function applyMaxZoom()
        if updatingMaxZoom then
            return
        end
        if player.CameraMaxZoomDistance < MAX_ZOOM_DISTANCE then
            updatingMaxZoom = true
            player.CameraMaxZoomDistance = MAX_ZOOM_DISTANCE
            updatingMaxZoom = false
        end
    end

    applyMaxZoom()
    player:GetPropertyChangedSignal("CameraMaxZoomDistance"):Connect(applyMaxZoom)
end

--// Handle initial camera and camera replacement
bindCamera(camera)
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    bindCamera(workspace.CurrentCamera)
end)
