-- Drag Parts Tool: adds a "Drag Parts" Tool to your Backpack (inventory).
-- Equip the tool, then touch (or click) a part to unanchor and drag it around.
-- Mobile and PC. The part you are holding is highlighted blue while you drag it.
-- Two round buttons appear on the left side while the tool is equipped:
--   FREEZE when ON (default), a part is anchored where you let go; when OFF it falls
--   RESET  puts every part you moved back where it was and re-anchors it
-- Parts that are ALREADY unanchored are dragged "server side": they are moved through physics ownership,
-- so other players see them move too (highlight is GREEN). Anchored parts can only be changed on your own
-- screen (highlight is BLUE), because a client cannot change what the server has anchored.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local LocalPlayer = Players.LocalPlayer
local isMobile = UserInputService.TouchEnabled

-- running the script again replaces the old one
if _G.DragPartsCleanup then
    pcall(_G.DragPartsCleanup)
end

local TOOL_NAME = "Drag Parts"
local enabled = false
local freeze = true
local touched = {}  -- part -> { anchored = bool, cf = CFrame, joints = {Instance} }  (for RESET)
local grab = nil    -- the part being dragged right now
local currentTool = nil

-- lets this client simulate the parts it unanchors
pcall(function() sethiddenproperty(LocalPlayer, "SimulationRadius", math.huge) end)
pcall(function() sethiddenproperty(LocalPlayer, "MaxSimulationRadius", math.huge) end)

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
    -- leave players and NPCs alone
    local model = part:FindFirstAncestorOfClass("Model")
    if model and model:FindFirstChildOfClass("Humanoid") then return nil end
    return part, result.Position, ray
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

local function beginGrab(input)
    if not enabled or grab then return false end
    local part, hitPos, ray = pickPart(input.Position)
    if not part then return false end
    local serverSide = not part.Anchored -- already unanchored: move it so everyone sees it
    -- (a welded model keeps its welds in that case, so the whole thing moves together)
    local disabledJoints = serverSide and {} or detachJoints(part)
    if not touched[part] then
        touched[part] = { anchored = part.Anchored, cf = part.CFrame, joints = disabledJoints }
    else
        for _, j in ipairs(disabledJoints) do
            table.insert(touched[part].joints, j)
        end
    end
    if not serverSide then part.Anchored = false end
    part.AssemblyLinearVelocity = Vector3.zero
    part.AssemblyAngularVelocity = Vector3.zero

    local hl = Instance.new("Highlight")
    hl.Name = "DragHighlight"
    hl.Adornee = part
    hl.FillColor = serverSide and Color3.fromRGB(60, 220, 100) or Color3.fromRGB(0, 170, 255) -- green = everyone sees it
    hl.OutlineColor = Color3.fromRGB(255, 255, 255)
    hl.FillTransparency = 0.4
    hl.OutlineTransparency = 0
    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    hl.Parent = part

    grab = {
        part = part,
        server = serverSide,
        hl = hl,
        input = input,
        pos = input.Position,
        rot = part.CFrame - part.CFrame.Position,
        lastPos = part.Position,
        vel = Vector3.zero,
        dist = (hitPos - ray.Origin).Magnitude, -- keep the part at the same distance from the camera
        offset = part.Position - hitPos,        -- and keep the spot you touched under your finger
    }
    return true
end

local function endGrab()
    if not grab then return end
    local g = grab
    grab = nil
    if g.hl then g.hl:Destroy() end
    if g.part.Parent then
        if g.server then
            -- anchoring here would only happen on our screen and would cut the part off from the server,
            -- so it stays a normal physics part; FREEZE just takes its speed away
            if freeze then
                g.part.AssemblyLinearVelocity = Vector3.zero
                g.part.AssemblyAngularVelocity = Vector3.zero
            else
                local vel = g.vel
                if vel.Magnitude > 150 then vel = vel.Unit * 150 end
                g.part.AssemblyLinearVelocity = vel
            end
        elseif freeze then
            g.part.AssemblyLinearVelocity = Vector3.zero
            g.part.AssemblyAngularVelocity = Vector3.zero
            g.part.Anchored = true
        else
            g.part.Anchored = false
            local vel = g.vel
            if vel.Magnitude > 150 then
                vel = vel.Unit * 150
            end
            g.part.AssemblyLinearVelocity = vel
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

local function resolveCollision(part, fromPos, targetPos, rot)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = LocalPlayer.Character and { part, LocalPlayer.Character } or { part }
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

local renderConn = RunService.RenderStepped:Connect(function(dt)
    if grab then
        if not grab.part.Parent then
            if grab.hl then grab.hl:Destroy() end
            grab = nil
            return
        end
        local cam = workspace.CurrentCamera
        if not cam then return end
        local ray = cam:ScreenPointToRay(grab.pos.X, grab.pos.Y)
        local targetPos = ray.Origin + ray.Direction * grab.dist + grab.offset
        local desiredPos = grab.lastPos:Lerp(targetPos, math.clamp(dt * 25, 0, 1))
        local newPos = resolveCollision(grab.part, grab.lastPos, desiredPos, grab.rot)
        if dt > 0 then
            grab.vel = (newPos - grab.lastPos) / dt
        end
        grab.lastPos = newPos
        if not grab.server then grab.part.Anchored = false end
        grab.part.AssemblyLinearVelocity = Vector3.zero
        grab.part.AssemblyAngularVelocity = Vector3.zero
        grab.part.CFrame = CFrame.new(newPos) * grab.rot
    end
end)

local inputChangedConn = UserInputService.InputChanged:Connect(function(input)
    if not grab then return end
    if input == grab.input or input.UserInputType == Enum.UserInputType.MouseMovement then
        grab.pos = input.Position
    end
end)

local inputEndedConn = UserInputService.InputEnded:Connect(function(input)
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
gui.Name = "DragPartsButtons"
gui.ResetOnSpawn = false
gui.DisplayOrder = 100
gui.Enabled = false
local okParent = pcall(function() gui.Parent = (gethui and gethui()) or game:GetService("CoreGui") end)
if not okParent or not gui.Parent then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end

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

local function setEnabled(value)
    if enabled == value then return end
    enabled = value
    gui.Enabled = value
    if value then
        ContextActionService:BindActionAtPriority("DragParts", onInput, false,
            Enum.ContextActionPriority.High.Value,
            Enum.UserInputType.Touch, Enum.UserInputType.MouseButton1, Enum.UserInputType.MouseMovement)
    else
        ContextActionService:UnbindAction("DragParts")
        endGrab()
    end
end

local function resetAll()
    endGrab()
    for part, data in pairs(touched) do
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
    end
    touched = {}
end

local freezeBtn = roundButton("FREEZE", "Stay where dropped", -40, function(btn)
    freeze = not freeze
    paint(btn, freeze)
end)
paint(freezeBtn, freeze)

roundButton("RESET", "Put everything back", 40, function()
    resetAll()
end)

-- ===================== Backpack Tool =====================
local toolConns = {}
local createdTool = false

local function disconnectToolConns()
    for _, c in ipairs(toolConns) do
        c:Disconnect()
    end
    toolConns = {}
end

local function bindTool(tool, owned)
    disconnectToolConns()
    currentTool = tool
    createdTool = owned
    table.insert(toolConns, tool.Equipped:Connect(function()
        setEnabled(true)
    end))
    table.insert(toolConns, tool.Unequipped:Connect(function()
        setEnabled(false)
    end))
    if LocalPlayer.Character and tool.Parent == LocalPlayer.Character then
        setEnabled(true)
    end
end

local function giveTool()
    local backpack = LocalPlayer:WaitForChild("Backpack")
    local char = LocalPlayer.Character
    local existing = (char and char:FindFirstChild(TOOL_NAME)) or backpack:FindFirstChild(TOOL_NAME)
    if existing and existing:IsA("Tool") then
        bindTool(existing, false)
        return
    end
    local tool = Instance.new("Tool")
    tool.Name = TOOL_NAME
    tool.RequiresHandle = false
    tool.CanBeDropped = false
    tool.ToolTip = "Touch or click a part to drag it"
    bindTool(tool, true)
    tool.Parent = backpack
end

giveTool()

local charAddedConn = LocalPlayer.CharacterAdded:Connect(function()
    setEnabled(false)
    task.defer(giveTool)
end)

_G.DragPartsCleanup = function()
    setEnabled(false)
    renderConn:Disconnect()
    inputChangedConn:Disconnect()
    inputEndedConn:Disconnect()
    charAddedConn:Disconnect()
    disconnectToolConns()
    if createdTool and currentTool and currentTool.Parent then
        currentTool:Destroy()
    end
    resetAll()
    gui:Destroy()
    _G.DragPartsCleanup = nil
end
