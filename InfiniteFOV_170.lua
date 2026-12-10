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

--// Camera sway settings
local SWAY_ENABLED = true
local TURN_SWAY_AMOUNT = 0.08
local STRAFE_SWAY_ANGLE = math.rad(2.5)
local MAX_SWAY_ANGLE = math.rad(6)
local SWAY_SMOOTHNESS = 10

--// Character sway settings
local CHARACTER_SWAY_ENABLED = true
local CHARACTER_TURN_SWAY = 0.12
local CHARACTER_MAX_ROLL = math.rad(12)
local CHARACTER_MAX_PITCH = math.rad(6)
local CHARACTER_SWAY_SMOOTHNESS = 10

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

--// Character sway state
local boundCharacter
local rootJoint
local baseRootC0
local charRoll = 0
local charPitch = 0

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

local function restoreCharacterJoint()
    if rootJoint and rootJoint.Parent and baseRootC0 then
        rootJoint.C0 = baseRootC0
    end
end

local function findRootJoint(character)
    local lowerTorso = character:FindFirstChild("LowerTorso")
    if lowerTorso then
        local r15Root = lowerTorso:FindFirstChild("Root")
        if r15Root and r15Root:IsA("Motor6D") then
            return r15Root
        end
    end

    local hrp = character:FindFirstChild("HumanoidRootPart")
    if hrp then
        local r6Root = hrp:FindFirstChild("RootJoint")
        if r6Root and r6Root:IsA("Motor6D") then
            return r6Root
        end
    end

    return nil
end

local function bindCharacter(character)
    restoreCharacterJoint()
    boundCharacter = character
    rootJoint = nil
    baseRootC0 = nil
    charRoll = 0
    charPitch = 0

    if not character then
        return
    end

    local joint = findRootJoint(character)
    if joint then
        rootJoint = joint
        baseRootC0 = joint.C0
    end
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

    if not SWAY_ENABLED then
        currentRoll = 0
        return 0, yawRate
    end

    local turnTarget = math.clamp(yawRate * TURN_SWAY_AMOUNT, -MAX_SWAY_ANGLE, MAX_SWAY_ANGLE)
    local strafeTarget = getStrafeSway(unscaledCFrame)
    local targetRoll = math.clamp(turnTarget + strafeTarget, -MAX_SWAY_ANGLE, MAX_SWAY_ANGLE)

    local alpha = 1 - math.exp(-SWAY_SMOOTHNESS * math.min(dt, 0.1))
    currentRoll = currentRoll + (targetRoll - currentRoll) * alpha
    return currentRoll, yawRate
end

local function updateCharacterSway(yawRate, dt)
    if not player then
        return
    end

    local character = player.Character
    if character ~= boundCharacter then
        bindCharacter(character)
    end

    if not character then
        return
    end

    if not rootJoint or not rootJoint.Parent then
        local joint = findRootJoint(character)
        if not joint then
            return
        end
        rootJoint = joint
        baseRootC0 = joint.C0
    end

    if not CHARACTER_SWAY_ENABLED then
        if math.abs(charRoll) > 1e-5 or math.abs(charPitch) > 1e-5 then
            charRoll = 0
            charPitch = 0
            restoreCharacterJoint()
        end
        return
    end

    local rootPart = character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local targetRoll = 0
    local targetPitch = 0

    if rootPart and rootPart:IsA("BasePart") and humanoid and humanoid.Health > 0 and not humanoid.Sit then
        local walkSpeed = math.max(humanoid.WalkSpeed, 1)
        local vel = rootPart.AssemblyLinearVelocity
        local flatVel = Vector3.new(vel.X, 0, vel.Z)

        local rightRatio = math.clamp(flatVel:Dot(rootPart.CFrame.RightVector) / walkSpeed, -1, 1)
        local forwardRatio = math.clamp(flatVel:Dot(rootPart.CFrame.LookVector) / walkSpeed, -1, 1)

        local turnRoll = math.clamp(yawRate * CHARACTER_TURN_SWAY, -CHARACTER_MAX_ROLL, CHARACTER_MAX_ROLL)
        local strafeRoll = -rightRatio * CHARACTER_MAX_ROLL

        targetRoll = math.clamp(turnRoll + strafeRoll, -CHARACTER_MAX_ROLL, CHARACTER_MAX_ROLL)
        targetPitch = math.clamp(-forwardRatio * CHARACTER_MAX_PITCH, -CHARACTER_MAX_PITCH, CHARACTER_MAX_PITCH)
    end

    local alpha = 1 - math.exp(-CHARACTER_SWAY_SMOOTHNESS * math.min(dt, 0.1))
    charRoll = charRoll + (targetRoll - charRoll) * alpha
    charPitch = charPitch + (targetPitch - charPitch) * alpha

    rootJoint.C0 = CFrame.new(baseRootC0.Position) * CFrame.Angles(charPitch, 0, charRoll) * baseRootC0.Rotation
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

--// Apply camera sway, character sway, and extend FOV past Roblox's 120-degree cap
RunService:BindToRenderStep(POST_RENDER_BIND, Enum.RenderPriority.Camera.Value + 1, function(dt)
    if not camera then
        return
    end

    applyEngineFOV()

    local unscaled = camera.CFrame
    local roll, yawRate = updateSwayRoll(unscaled, dt)
    updateCharacterSway(yawRate, dt)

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

--// Unlock infinite camera zoom-out distance and bind character sway across respawns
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

    bindCharacter(player.Character)
    player.CharacterAdded:Connect(bindCharacter)
end

--// Handle initial camera and camera replacement
bindCamera(camera)
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    bindCamera(workspace.CurrentCamera)
end)
