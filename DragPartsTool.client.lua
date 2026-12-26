-- Place this LocalScript in StarterPlayer > StarterPlayerScripts in Roblox Studio.
-- Works with DragPartsTool.server.lua (in ServerScriptService).
-- Equip the "Drag Parts" tool from your inventory to drag parts around (Mobile and PC).
-- All part movement, unanchoring, freezing, and highlights happen on the server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")

local LocalPlayer = Players.LocalPlayer
local isMobile = UserInputService.TouchEnabled

local TOOL_NAME = "Drag Parts"
local REMOTE_NAME = "DragPartsRemote"
local ACTION_NAME = "DragPartsToolAction"

local remote = ReplicatedStorage:WaitForChild(REMOTE_NAME)

local equipped = false
local freeze = true
local grab = nil

-- ===================== picking and dragging =====================
local function pickPart(screenPos)
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local ray = cam:ScreenPointToRay(screenPos.X, screenPos.Y)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = LocalPlayer.Character and { LocalPlayer.Character } or {}
    local result = workspace:Raycast(ray.Origin, ray.Direction * 3000, params)
    if not result then return nil end
    local part = result.Instance
    if part:IsA("Terrain") or not part:IsA("BasePart") then return nil end
    local model = part:FindFirstAncestorOfClass("Model")
    if model and model:FindFirstChildOfClass("Humanoid") then return nil end
    return part, result.Position, ray
end

local function computeTargetPos(screenPos, dist, offset)
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local ray = cam:ScreenPointToRay(screenPos.X, screenPos.Y)
    return ray.Origin + ray.Direction * dist + offset
end

local function endGrab()
    if not grab then return end
    grab = nil
    remote:FireServer("End", freeze)
end

local function beginGrab(input)
    if not equipped or grab then return false end
    local part, hitPos, ray = pickPart(input.Position)
    if not part then return false end

    local dist = (hitPos - ray.Origin).Magnitude
    local offset = part.Position - hitPos
    local targetPos = ray.Origin + ray.Direction * dist + offset

    grab = {
        part = part,
        input = input,
        pos = input.Position,
        dist = dist,
        offset = offset,
        lastSentPos = targetPos,
    }
    remote:FireServer("Begin", part, targetPos)
    return true
end

RunService.RenderStepped:Connect(function()
    if not grab then return end
    if not equipped or not grab.part.Parent then
        endGrab()
        return
    end
    local targetPos = computeTargetPos(grab.pos, grab.dist, grab.offset)
    if targetPos and (targetPos - grab.lastSentPos).Magnitude > 0.01 then
        grab.lastSentPos = targetPos
        remote:FireServer("Move", targetPos)
    end
end)

UserInputService.InputChanged:Connect(function(input)
    if not grab then return end
    if input == grab.input or input.UserInputType == Enum.UserInputType.MouseMovement then
        grab.pos = input.Position
    end
end)

UserInputService.InputEnded:Connect(function(input)
    if grab and input == grab.input then
        endGrab()
    end
end)

local function onInput(_, state, input)
    local isMouseMove = input.UserInputType == Enum.UserInputType.MouseMovement
    if state == Enum.UserInputState.Begin and not isMouseMove then
        if beginGrab(input) then return Enum.ContextActionResult.Sink end
    elseif state == Enum.UserInputState.Change then
        if grab then
            if isMouseMove or input == grab.input then
                grab.pos = input.Position
            end
            if input == grab.input then return Enum.ContextActionResult.Sink end
        end
    elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
        if grab and input == grab.input then
            endGrab()
            return Enum.ContextActionResult.Sink
        end
    end
    return Enum.ContextActionResult.Pass
end

-- ===================== FREEZE and RESET buttons (shown when equipped) =====================
local gui = Instance.new("ScreenGui")
gui.Name = "DragPartsToolButtons"
gui.ResetOnSpawn = false
gui.DisplayOrder = 100
gui.Enabled = false
gui.Parent = LocalPlayer:WaitForChild("PlayerGui")

local SIZE = isMobile and 58 or 52
local OFF_COLOR = Color3.fromRGB(35, 35, 35)
local ON_COLOR = Color3.fromRGB(60, 140, 80)

local function roundButton(text, caption, yOffset, callback)
    local btn = Instance.new("TextButton")
    btn.AnchorPoint = Vector2.new(0, 0.5)
    btn.Position = UDim2.new(0, 14, 0.5, yOffset)
    btn.Size = UDim2.fromOffset(SIZE, SIZE)
    btn.AutoButtonColor = false
    btn.BackgroundColor3 = OFF_COLOR
    btn.BackgroundTransparency = 0.4
    btn.BorderSizePixel = 0
    btn.Text = text
    btn.TextColor3 = Color3.new(1, 1, 1)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 13
    btn.Parent = gui
    Instance.new("UICorner", btn).CornerRadius = UDim.new(1, 0)
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.new(1, 1, 1)
    stroke.Transparency = 0.6
    stroke.Thickness = 2
    stroke.Parent = btn
    local cap = Instance.new("TextLabel")
    cap.BackgroundTransparency = 1
    cap.AnchorPoint = Vector2.new(0.5, 0)
    cap.Position = UDim2.new(0.5, 0, 1, 1)
    cap.Size = UDim2.fromOffset(SIZE + 20, 13)
    cap.Text = caption
    cap.TextColor3 = Color3.new(1, 1, 1)
    cap.TextTransparency = 0.2
    cap.TextStrokeTransparency = 0.5
    cap.Font = Enum.Font.GothamMedium
    cap.TextSize = 11
    cap.Parent = btn
    btn.Activated:Connect(function() callback(btn) end)
    return btn
end

local function paint(btn, on)
    btn.BackgroundColor3 = on and ON_COLOR or OFF_COLOR
    btn.BackgroundTransparency = on and 0.2 or 0.4
end

local freezeBtn = roundButton("FREEZE", "Stay where dropped", -40, function(btn)
    freeze = not freeze
    paint(btn, freeze)
end)
paint(freezeBtn, freeze)

roundButton("RESET", "Put everything back", 40, function()
    endGrab()
    remote:FireServer("Reset")
end)

-- ===================== track Tool equip / unequip =====================
local function setEquipped(value)
    if equipped == value then return end
    equipped = value
    gui.Enabled = value
    if value then
        ContextActionService:BindActionAtPriority(ACTION_NAME, onInput, false,
            Enum.ContextActionPriority.High.Value,
            Enum.UserInputType.Touch, Enum.UserInputType.MouseButton1, Enum.UserInputType.MouseMovement)
    else
        ContextActionService:UnbindAction(ACTION_NAME)
        endGrab()
    end
end

local function watchCharacter(character)
    local function checkEquipped()
        local tool = character:FindFirstChild(TOOL_NAME)
        setEquipped(tool ~= nil and tool:IsA("Tool"))
    end
    checkEquipped()
    character.ChildAdded:Connect(function(child)
        if child.Name == TOOL_NAME and child:IsA("Tool") then
            setEquipped(true)
        end
    end)
    character.ChildRemoved:Connect(function(child)
        if child.Name == TOOL_NAME and child:IsA("Tool") then
            checkEquipped()
        end
    end)
end

if LocalPlayer.Character then
    watchCharacter(LocalPlayer.Character)
end
LocalPlayer.CharacterAdded:Connect(watchCharacter)
LocalPlayer.CharacterRemoving:Connect(function()
    setEquipped(false)
end)
