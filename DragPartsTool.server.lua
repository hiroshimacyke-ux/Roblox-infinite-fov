-- Place this Script in ServerScriptService in Roblox Studio.
-- Gives every player a "Drag Parts" Tool in their inventory (StarterPack)
-- and runs all unanchoring, dragging, freezing, highlighting, and resetting
-- on the SERVER so every player sees the changes.
-- Pair with DragPartsTool.client.lua in StarterPlayer > StarterPlayerScripts.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPack = game:GetService("StarterPack")

if not RunService:IsServer() then
    return
end

local TOOL_NAME = "Drag Parts"
local REMOTE_NAME = "DragPartsRemote"
local MAX_GRAB_DISTANCE = 3000
local MAX_THROW_SPEED = 150

-- Create or reuse the RemoteEvent in ReplicatedStorage
local remote = ReplicatedStorage:FindFirstChild(REMOTE_NAME)
if not remote then
    remote = Instance.new("RemoteEvent")
    remote.Name = REMOTE_NAME
    remote.Parent = ReplicatedStorage
end

-- Create the Tool and place it in StarterPack (player inventory)
local function buildTool()
    local tool = Instance.new("Tool")
    tool.Name = TOOL_NAME
    tool.RequiresHandle = false
    tool.CanBeDropped = false
    tool.ToolTip = "Touch or click a part to drag it"
    return tool
end

if not StarterPack:FindFirstChild(TOOL_NAME) then
    buildTool().Parent = StarterPack
end

-- Also give the tool to any players who spawned before this script ran
for _, player in ipairs(Players:GetPlayers()) do
    local backpack = player:FindFirstChildOfClass("Backpack")
    local character = player.Character
    local hasInBackpack = backpack and backpack:FindFirstChild(TOOL_NAME)
    local hasInCharacter = character and character:FindFirstChild(TOOL_NAME)
    if backpack and not hasInBackpack and not hasInCharacter then
        buildTool().Parent = backpack
    end
end

local touched = {}   -- part -> { anchored = bool, cf = CFrame, joints = {Instance}, owner = Player }
local grabs = {}     -- player -> { part, hl, rot, targetPos, lastPos, vel }
local partOwner = {} -- part -> player currently holding it

local function hasToolEquipped(player)
    local char = player.Character
    if not char then return false end
    local tool = char:FindFirstChild(TOOL_NAME)
    return tool ~= nil and tool:IsA("Tool")
end

local function isValidPart(part)
    if typeof(part) ~= "Instance" or not part:IsA("BasePart") or part:IsA("Terrain") then
        return false
    end
    if not part:IsDescendantOf(workspace) then
        return false
    end
    local model = part:FindFirstAncestorOfClass("Model")
    if model and model:FindFirstChildOfClass("Humanoid") then
        return false
    end
    return true
end

local function detachJoints(part)
    local disabled = {}
    for _, j in ipairs(part:GetJoints()) do
        if (j:IsA("WeldConstraint") or j:IsA("JointInstance")) and j.Enabled then
            j.Enabled = false
            table.insert(disabled, j)
        end
    end
    return disabled
end

local function endGrab(player, shouldFreeze)
    local g = grabs[player]
    if not g then return end
    grabs[player] = nil
    if partOwner[g.part] == player then
        partOwner[g.part] = nil
    end
    if g.hl and g.hl.Parent then
        g.hl:Destroy()
    end
    if g.part and g.part.Parent then
        if shouldFreeze then
            g.part.AssemblyLinearVelocity = Vector3.zero
            g.part.AssemblyAngularVelocity = Vector3.zero
            g.part.Anchored = true
        else
            g.part.Anchored = false
            local vel = g.vel
            if vel.Magnitude > MAX_THROW_SPEED then
                vel = vel.Unit * MAX_THROW_SPEED
            end
            g.part.AssemblyLinearVelocity = vel
        end
    end
end

local function beginGrab(player, part, targetPos)
    if not hasToolEquipped(player) then return end
    if not isValidPart(part) then return end
    if typeof(targetPos) ~= "Vector3" then return end
    if partOwner[part] and partOwner[part] ~= player then return end

    -- Basic distance check from character
    local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
    if root and (part.Position - root.Position).Magnitude > MAX_GRAB_DISTANCE then
        return
    end

    endGrab(player, true)

    local disabledJoints = detachJoints(part)
    if not touched[part] then
        touched[part] = {
            anchored = part.Anchored,
            cf = part.CFrame,
            joints = disabledJoints,
            owner = player,
        }
    else
        for _, j in ipairs(disabledJoints) do
            table.insert(touched[part].joints, j)
        end
    end

    part.Anchored = false
    part.AssemblyLinearVelocity = Vector3.zero
    part.AssemblyAngularVelocity = Vector3.zero

    local hl = Instance.new("Highlight")
    hl.Name = "DragHighlight"
    hl.Adornee = part
    hl.FillColor = Color3.fromRGB(0, 170, 255)
    hl.OutlineColor = Color3.fromRGB(255, 255, 255)
    hl.FillTransparency = 0.4
    hl.OutlineTransparency = 0
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Parent = part

    partOwner[part] = player
    grabs[player] = {
        part = part,
        hl = hl,
        rot = part.CFrame - part.CFrame.Position,
        targetPos = targetPos,
        lastPos = part.Position,
        vel = Vector3.zero,
    }
end

local function resetPlayerParts(player)
    endGrab(player, true)
    for part, data in pairs(touched) do
        if data.owner == player and not partOwner[part] then
            if part.Parent then
                part.AssemblyLinearVelocity = Vector3.zero
                part.AssemblyAngularVelocity = Vector3.zero
                part.CFrame = data.cf
                part.Anchored = data.anchored
                for _, j in ipairs(data.joints) do
                    if j.Parent then
                        j.Enabled = true
                    end
                end
            end
            touched[part] = nil
        end
    end
end

local COLLISION_SKIN = 0.03
local MAX_CAST_SIZE = 512
local MAX_CAST_DIST = 1024

local function castShape(pos, rot, castSize, isBall, radius, sweep, params)
    local hit
    if isBall then
        hit = workspace:Spherecast(pos, radius, sweep, params)
    else
        hit = workspace:Blockcast(CFrame.new(pos) * rot, castSize, sweep, params)
    end
    if not hit then
        hit = workspace:Raycast(pos, sweep, params)
    end
    return hit
end

local function resolveCollision(player, part, fromPos, targetPos, rot)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = player.Character and { part, player.Character } or { part }
    params.RespectCanCollide = true
    params.IgnoreWater = true

    local size = part.Size
    local isBall = part:IsA("Part") and part.Shape == Enum.PartType.Ball
    local radius = math.clamp(math.min(size.X, size.Y, size.Z) * 0.5 - COLLISION_SKIN, 0.05, MAX_CAST_SIZE)
    local castSize = Vector3.new(
        math.clamp(size.X - COLLISION_SKIN, 0.05, MAX_CAST_SIZE),
        math.clamp(size.Y - COLLISION_SKIN, 0.05, MAX_CAST_SIZE),
        math.clamp(size.Z - COLLISION_SKIN, 0.05, MAX_CAST_SIZE)
    )

    local pos = fromPos
    local remaining = targetPos - fromPos

    for _ = 1, 3 do
        local dist = remaining.Magnitude
        if dist < 1e-4 then break end
        local dir = remaining / dist
        local sweep = dir * math.min(dist, MAX_CAST_DIST)
        local hit = castShape(pos, rot, castSize, isBall, radius, sweep, params)
        if not hit then
            pos = pos + sweep
            remaining = remaining - sweep
            if remaining.Magnitude < 1e-4 then break end
        else
            local safeDist = math.max(hit.Distance - COLLISION_SKIN, 0)
            pos = pos + dir * safeDist
            local leftover = remaining - dir * safeDist
            local intoSurface = leftover:Dot(hit.Normal)
            if intoSurface < 0 then
                remaining = leftover - hit.Normal * intoSurface
            else
                break
            end
        end
    end

    return pos
end

RunService.Heartbeat:Connect(function(dt)
    for player, g in pairs(grabs) do
        if not player.Parent or not g.part.Parent or not hasToolEquipped(player) then
            endGrab(player, true)
        else
            local desiredPos = g.lastPos:Lerp(g.targetPos, math.clamp(dt * 25, 0, 1))
            local newPos = resolveCollision(player, g.part, g.lastPos, desiredPos, g.rot)
            if dt > 0 then
                g.vel = (newPos - g.lastPos) / dt
            end
            g.lastPos = newPos
            g.part.Anchored = false
            g.part.AssemblyLinearVelocity = Vector3.zero
            g.part.AssemblyAngularVelocity = Vector3.zero
            g.part.CFrame = CFrame.new(newPos) * g.rot
        end
    end
end)

remote.OnServerEvent:Connect(function(player, action, arg1, arg2)
    if action == "Begin" then
        beginGrab(player, arg1, arg2)
    elseif action == "Move" then
        local g = grabs[player]
        if g and typeof(arg1) == "Vector3" then
            g.targetPos = arg1
        end
    elseif action == "End" then
        endGrab(player, arg1 ~= false)
    elseif action == "Reset" then
        resetPlayerParts(player)
    end
end)

Players.PlayerRemoving:Connect(function(player)
    endGrab(player, true)
end)
