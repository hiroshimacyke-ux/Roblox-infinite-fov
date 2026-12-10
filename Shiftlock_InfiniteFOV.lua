-- =============================================================================
-- Combined ShiftLock + Infinite FOV (70-170° + Infinite Zoom-Out)
-- =============================================================================
if not game:IsLoaded() then
    pcall(function() game.Loaded:Wait() end)
end

local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    pcall(function() Players:GetPropertyChangedSignal("LocalPlayer"):Wait() end)
    LocalPlayer = Players.LocalPlayer
end

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local HapticService = game:GetService("HapticService")

local globalEnv = (getgenv and getgenv()) or _G
local LEGACY_SHIFTLOCK_ID = "Refined_ShiftLock_Singleton_Instance"
local SCRIPT_ID = "Refined_ShiftLock_InfiniteFOV_Singleton"

for _, id in ipairs({ LEGACY_SHIFTLOCK_ID, SCRIPT_ID }) do
    if globalEnv[id] and type(globalEnv[id].Destroy) == "function" then
        pcall(function() globalEnv[id].Destroy() end)
        globalEnv[id] = nil
        task.wait(0.05)
    end
end

-- Unbind any legacy standalone render steps (e.g. older sway-enabled InfiniteFOV_170.lua runs)
for _, legacyBind in ipairs({ "InfiniteFOV_Restore", "InfiniteFOV_Apply", "ShiftLock_Sync" }) do
    pcall(function() RunService:UnbindFromRenderStep(legacyBind) end)
end

local Janitor = { Connections = {}, Instances = {}, RenderSteps = {}, Actions = {}, Cleanups = {} }
function Janitor:AddConnection(conn) table.insert(self.Connections, conn) return conn end
function Janitor:AddInstance(ins) table.insert(self.Instances, ins) return ins end
function Janitor:AddRenderStep(name) table.insert(self.RenderSteps, name) return name end
function Janitor:AddAction(name) table.insert(self.Actions, name) return name end
function Janitor:AddCleanup(fn) table.insert(self.Cleanups, fn) return fn end

function Janitor.Destroy()
    for _, name in ipairs(Janitor.RenderSteps) do pcall(function() RunService:UnbindFromRenderStep(name) end) end
    for _, conn in ipairs(Janitor.Connections) do if conn and conn.Connected then conn:Disconnect() end end
    for _, fn in ipairs(Janitor.Cleanups) do pcall(fn) end
    for _, ins in ipairs(Janitor.Instances) do if ins and ins.Parent then ins:Destroy() end end
    for _, name in ipairs(Janitor.Actions) do pcall(function() ContextActionService:UnbindAction(name) end) end
    local UserGameSettings = UserSettings():GetService("UserGameSettings")
    UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    pcall(function() UserGameSettings.RotationType = Enum.RotationType.MovementRelative end)
    pcall(function() LocalPlayer:GetMouse().Icon = "" end)
    pcall(function() LocalPlayer.DevCameraOcclusionMode = Enum.DevCameraOcclusionMode.Zoom end)
end
globalEnv[SCRIPT_ID] = Janitor

-- =============================================================================
-- 1. Infinite FOV Settings & State
-- =============================================================================
local MIN_FOV = 70
local MAX_FOV = 170
local ENGINE_MAX_FOV = 120
local MAX_SAFE_FOV = 179
local FOV_STEP = 5
local MAX_ZOOM_DISTANCE = math.huge

local PRE_RENDER_BIND = "ShiftLock_InfiniteFOV_Restore"
local POST_RENDER_BIND = "ShiftLock_InfiniteFOV_Sync"

local camera = workspace.CurrentCamera
local currentFOV = math.clamp(camera and camera.FieldOfView or MIN_FOV, MIN_FOV, MAX_FOV)
local fovConn
local lastUnscaledCFrame
local lastModifiedCFrame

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

Janitor:AddCleanup(function()
    if fovConn then
        fovConn:Disconnect()
        fovConn = nil
    end
    restoreCameraCFrame(camera)
end)

-- =============================================================================
-- 2. ShiftLock GUI
-- =============================================================================
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui", 10)
local UserGameSettings = UserSettings():GetService("UserGameSettings")

local function SyncRotationSettings(enabled)
    pcall(function()
        if enabled then
            if UserGameSettings.RotationType ~= Enum.RotationType.CameraRelative then
                UserGameSettings.RotationType = Enum.RotationType.CameraRelative
            end
        else
            if UserGameSettings.RotationType ~= Enum.RotationType.MovementRelative then
                UserGameSettings.RotationType = Enum.RotationType.MovementRelative
            end
        end
    end)
end

local ShiftLockGui = Instance.new("ScreenGui")
ShiftLockGui.Name = "ShiftLock_V1_Refined"
ShiftLockGui.ResetOnSpawn = false
ShiftLockGui.DisplayOrder = 10
ShiftLockGui.Parent = PlayerGui
Janitor:AddInstance(ShiftLockGui)

local LockButton = Instance.new("ImageButton")
LockButton.Name = "LockButton"
LockButton.Parent = ShiftLockGui
LockButton.AnchorPoint = Vector2.new(0.5, 0.5)
LockButton.Position = UDim2.new(0.83, 0, 0.83, 0)
LockButton.Size = UDim2.new(0.045, 0, 0.045, 0)
LockButton.BackgroundTransparency = 1
LockButton.ZIndex = 10
LockButton.Image = "rbxasset://textures/ui/mouseLock_off@2x.png"

local UIAspect = Instance.new("UIAspectRatioConstraint")
UIAspect.AspectRatio = 1
UIAspect.AspectType = Enum.AspectType.ScaleWithParentSize
UIAspect.Parent = LockButton

local Crosshair = Instance.new("ImageLabel")
Crosshair.Name = "Crosshair"
Crosshair.Parent = ShiftLockGui
Crosshair.AnchorPoint = Vector2.new(0.5, 0.5)
Crosshair.Position = UDim2.new(0.5, 0, 0.5, -29)
Crosshair.Size = UDim2.new(0, 32, 0, 32)
Crosshair.BackgroundTransparency = 1
Crosshair.Image = "rbxasset://textures/MouseLockedCursor.png"
Crosshair.Visible = false

-- =============================================================================
-- 3. ShiftLock State & Logic
-- =============================================================================
local isShiftLockEnabled = false
local OFFSET_VAL = 1.75
local isMobile = false
local MOUSE_SINK_ACTION = "DisableRightClickAction"
Janitor:AddAction(MOUSE_SINK_ACTION)

local isCameraAnimated = false
local animatedFrameCounter = 0
local currentTargetZoom = 12.5
local smoothedOffset = 0
local FIRST_PERSON_THRESHOLD = 0.999

local function handleRightClick()
    return Enum.ContextActionResult.Sink
end

local function enforceShiftLock(cam)
    local character = LocalPlayer.Character
    local rootPart = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")

    local isDeadState = (not character or not humanoid or humanoid.Health <= 0 or not rootPart)
    local isCurrentlyAnimated = false

    if not isDeadState then
        if cam.CameraType == Enum.CameraType.Scriptable or cam.CameraSubject ~= humanoid then
            isCurrentlyAnimated = true
        end
    end

    if isCurrentlyAnimated then
        animatedFrameCounter = 0
        isCameraAnimated = true
    else
        if animatedFrameCounter > 0 then
            animatedFrameCounter = animatedFrameCounter - 1
            isCameraAnimated = true
        else
            isCameraAnimated = false
        end
    end

    if isShiftLockEnabled then
        UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
        SyncRotationSettings(true)
        Crosshair.Visible = (not isCameraAnimated) and isMobile

        pcall(function()
            if LocalPlayer.DevCameraOcclusionMode ~= Enum.DevCameraOcclusionMode.Invisicam then
                LocalPlayer.DevCameraOcclusionMode = Enum.DevCameraOcclusionMode.Invisicam
            end
        end)
    else
        Crosshair.Visible = false
    end

    local dynamicInvisicamDistance = currentTargetZoom
    if cam.Focus then
        dynamicInvisicamDistance = (cam.Focus.Position - cam.CFrame.Position).Magnitude
    end

    local isFirstPerson = (dynamicInvisicamDistance < FIRST_PERSON_THRESHOLD)
    local targetOffset = (isShiftLockEnabled and not isFirstPerson and not isCameraAnimated) and OFFSET_VAL or 0

    smoothedOffset = targetOffset

    if smoothedOffset ~= 0 or isShiftLockEnabled then
        local shiftedCFrame = cam.CFrame * CFrame.new(smoothedOffset, 0, 0)
        cam.CFrame = shiftedCFrame
        cam.Focus = shiftedCFrame * CFrame.new(0, 0, -dynamicInvisicamDistance)
    end
end

local function ToggleShiftLock(forceState)
    if forceState ~= nil then
        isShiftLockEnabled = forceState
    else
        isShiftLockEnabled = not isShiftLockEnabled
    end

    task.spawn(function()
        local gamepad = Enum.UserInputType.Gamepad1
        if HapticService:IsVibrationSupported(gamepad) then
            pcall(function()
                HapticService:SetMotor(gamepad, Enum.VibrationMotor.Large, 0.4)
                task.wait(0.05)
                HapticService:SetMotor(gamepad, Enum.VibrationMotor.Large, 0)
            end)
        end
    end)

    if isShiftLockEnabled then
        LockButton.Image = "rbxasset://textures/ui/mouseLock_on@2x.png"
        LocalPlayer:GetMouse().Icon = "rbxasset://textures/MouseLockedCursor.png"
        SyncRotationSettings(true)

        if not isMobile then
            ContextActionService:BindActionAtPriority(
                MOUSE_SINK_ACTION, handleRightClick, false,
                Enum.ContextActionPriority.High.Value + 100, Enum.UserInputType.MouseButton2
            )
        end

        pcall(function()
            UserGameSettings.ComputerCameraMovementMode = Enum.ComputerCameraMovementMode.Classic
            UserGameSettings.TouchCameraMovementMode = Enum.TouchCameraMovementMode.Classic
        end)
    else
        LockButton.Image = "rbxasset://textures/ui/mouseLock_off@2x.png"
        LocalPlayer:GetMouse().Icon = ""
        ContextActionService:UnbindAction(MOUSE_SINK_ACTION)
        SyncRotationSettings(false)
        UserInputService.MouseBehavior = Enum.MouseBehavior.Default

        pcall(function()
            LocalPlayer.DevCameraOcclusionMode = Enum.DevCameraOcclusionMode.Zoom
        end)
    end
end

-- =============================================================================
-- 4. Unified Camera Render Pipeline (Restore -> ShiftLock -> Extended FOV)
-- =============================================================================
pcall(function() RunService:UnbindFromRenderStep(PRE_RENDER_BIND) end)
RunService:BindToRenderStep(PRE_RENDER_BIND, Enum.RenderPriority.Camera.Value - 1, function()
    restoreCameraCFrame(camera)
end)
Janitor:AddRenderStep(PRE_RENDER_BIND)

pcall(function() RunService:UnbindFromRenderStep(POST_RENDER_BIND) end)
RunService:BindToRenderStep(POST_RENDER_BIND, Enum.RenderPriority.Camera.Value + 1, function()
    local cam = workspace.CurrentCamera
    if cam ~= camera then
        bindCamera(cam)
    end
    if not camera then
        return
    end

    local origCFrame = camera.CFrame

    -- Apply ShiftLock offset first while CFrame is orthonormal so offset isn't distorted by FOV scale
    enforceShiftLock(camera)

    -- Apply engine FOV (clamped to 120) and CFrame projection scaling for FOV > 120
    applyEngineFOV()
    if currentFOV > ENGINE_MAX_FOV then
        local effectiveFOV = math.min(currentFOV, MAX_SAFE_FOV)
        local scale = math.tan(math.rad(effectiveFOV * 0.5)) / math.tan(math.rad(ENGINE_MAX_FOV * 0.5))
        camera.CFrame = camera.CFrame * CFrame.new(0, 0, 0, scale, 0, 0, 0, scale, 0, 0, 0, 1)
    end

    if camera.CFrame ~= origCFrame then
        lastUnscaledCFrame = origCFrame
        lastModifiedCFrame = camera.CFrame
    end
end)
Janitor:AddRenderStep(POST_RENDER_BIND)

-- =============================================================================
-- 5. Device UI, Input, Zoom & Camera Bindings
-- =============================================================================
local function isTouchDevice(lastInputType)
    if lastInputType == Enum.UserInputType.Touch then
        return true
    end
    if lastInputType == Enum.UserInputType.Keyboard
        or lastInputType == Enum.UserInputType.MouseMovement
        or lastInputType == Enum.UserInputType.MouseButton1
        or lastInputType == Enum.UserInputType.MouseButton2
        or lastInputType == Enum.UserInputType.MouseWheel then
        return false
    end
    return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function UpdateDeviceUI(lastInputType)
    isMobile = isTouchDevice(lastInputType)
    pcall(function() LocalPlayer.DevEnableMouseLock = false end)

    if isMobile then
        LockButton.Visible = true
        ContextActionService:UnbindAction(MOUSE_SINK_ACTION)
    else
        LockButton.Visible = false
        if isShiftLockEnabled then
            ContextActionService:BindActionAtPriority(
                MOUSE_SINK_ACTION, handleRightClick, false,
                Enum.ContextActionPriority.High.Value + 100, Enum.UserInputType.MouseButton2
            )
        end
    end
end

-- Mouse wheel FOV control
Janitor:AddConnection(UserInputService.InputChanged:Connect(function(input, processed)
    if processed then
        return
    end

    if input.UserInputType == Enum.UserInputType.MouseWheel then
        currentFOV = math.clamp(
            currentFOV - (input.Position.Z * FOV_STEP),
            MIN_FOV,
            MAX_FOV
        )

        applyEngineFOV()
    end
end))

-- Track zoom distance fallback for ShiftLock
Janitor:AddConnection(UserInputService.PointerAction:Connect(function(wheelDelta)
    if wheelDelta ~= 0 then
        currentTargetZoom = wheelDelta > 0
            and math.max(0.6, currentTargetZoom - 1.5)
            or math.min(LocalPlayer.CameraMaxZoomDistance, currentTargetZoom + 1.5)
    end
end))

-- ShiftLock keybind (PC) and button (Mobile)
Janitor:AddConnection(UserInputService.InputBegan:Connect(function(input, gpe)
    if gpe then return end
    if not isMobile and (input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift) then
        ToggleShiftLock()
    end
end))

Janitor:AddConnection(LockButton.Activated:Connect(function()
    if isMobile then
        ToggleShiftLock()
    end
end))

Janitor:AddConnection(UserInputService.LastInputTypeChanged:Connect(UpdateDeviceUI))
UpdateDeviceUI(UserInputService:GetLastInputType())

-- Unlock infinite camera zoom-out distance
if LocalPlayer then
    local updatingMaxZoom = false
    local function applyMaxZoom()
        if updatingMaxZoom then
            return
        end
        if LocalPlayer.CameraMaxZoomDistance < MAX_ZOOM_DISTANCE then
            updatingMaxZoom = true
            LocalPlayer.CameraMaxZoomDistance = MAX_ZOOM_DISTANCE
            updatingMaxZoom = false
        end
    end

    applyMaxZoom()
    Janitor:AddConnection(LocalPlayer:GetPropertyChangedSignal("CameraMaxZoomDistance"):Connect(applyMaxZoom))
end

-- Re-apply ShiftLock state on respawn
Janitor:AddConnection(LocalPlayer.CharacterAdded:Connect(function()
    currentTargetZoom = 12.5
    smoothedOffset = 0
    if isShiftLockEnabled then
        LocalPlayer:GetMouse().Icon = "rbxasset://textures/MouseLockedCursor.png"
        SyncRotationSettings(true)
        if not isMobile then
            ContextActionService:BindActionAtPriority(
                MOUSE_SINK_ACTION, handleRightClick, false,
                Enum.ContextActionPriority.High.Value + 100, Enum.UserInputType.MouseButton2
            )
        end
    else
        SyncRotationSettings(false)
        UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    end
end))

-- Handle initial camera and camera replacement
bindCamera(camera)
Janitor:AddConnection(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    bindCamera(workspace.CurrentCamera)
end))
