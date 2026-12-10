-- Place this Script in ServerScriptService in Roblox Studio.
-- Pulses an outline-only Highlight on every player's character (including any equipped Tool)
-- every PULSE_INTERVAL seconds.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

if not RunService:IsServer() then
    return
end

--// Settings
local PULSE_INTERVAL = 5
local PULSE_DURATION = 1.5
local OUTLINE_COLOR = Color3.fromRGB(255, 255, 255)
local OUTLINE_TRANSPARENCY = 0
local HIGHLIGHT_NAME = "PulseHighlight"

local function applyPulseHighlight(character)
    if not character or not character.Parent then
        return
    end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not humanoid or humanoid.Health <= 0 then
        return
    end

    local existing = character:FindFirstChild(HIGHLIGHT_NAME)
    if existing then
        existing:Destroy()
    end

    -- A Highlight parented to Character automatically outlines the character
    -- and any equipped Tool parented inside Character.
    local highlight = Instance.new("Highlight")
    highlight.Name = HIGHLIGHT_NAME
    highlight.Adornee = character
    highlight.FillTransparency = 1
    highlight.OutlineColor = OUTLINE_COLOR
    highlight.OutlineTransparency = OUTLINE_TRANSPARENCY
    highlight.DepthMode = Enum.HighlightDepthMode.Occluded
    highlight.Parent = character

    Debris:AddItem(highlight, PULSE_DURATION)
end

task.spawn(function()
    while true do
        for _, player in ipairs(Players:GetPlayers()) do
            if player.Character then
                applyPulseHighlight(player.Character)
            end
        end
        task.wait(PULSE_INTERVAL)
    end
end)
