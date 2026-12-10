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

local PRE_RENDER_BIND = "InfiniteFOV_Restore"
local POST_RENDER_BIND = "InfiniteFOV_Apply"

--// State
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local currentFOV = math.clamp(camera and camera.FieldOfView or MIN_FOV, MIN_FOV, MAX_FOV)
local fovConn
local lastUnscaledCFrame
local lastScaledCFrame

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
    if targetCamera and lastScaledCFrame and targetCamera.CFrame == lastScaledCFrame then
        targetCamera.CFrame = lastUnscaledCFrame
    end
    lastUnscaledCFrame = nil
    lastScaledCFrame = nil
end

local function bindCamera(newCamera)
    if fovConn then
        fovConn:Disconnect()
        fovConn = nil
    end

    restoreCameraCFrame(camera)

    camera = newCamera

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

--// Extend FOV past Roblox's 120-degree FieldOfView cap via camera CFrame projection scaling
RunService:BindToRenderStep(POST_RENDER_BIND, Enum.RenderPriority.Camera.Value + 1, function()
    if not camera then
        return
    end

    applyEngineFOV()

    if currentFOV > ENGINE_MAX_FOV then
        local effectiveFOV = math.min(currentFOV, MAX_SAFE_FOV)
        local scale = math.tan(math.rad(effectiveFOV * 0.5)) / math.tan(math.rad(ENGINE_MAX_FOV * 0.5))
        local unscaled = camera.CFrame
        local scaled = unscaled * CFrame.new(0, 0, 0, scale, 0, 0, 0, scale, 0, 0, 0, 1)
        lastUnscaledCFrame = unscaled
        lastScaledCFrame = scaled
        camera.CFrame = scaled
    end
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
