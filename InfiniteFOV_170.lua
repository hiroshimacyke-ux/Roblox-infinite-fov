--// Services
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

--// Player and camera
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

--// Settings
local MIN_FOV = 70
local MAX_FOV = 170
local STEP = 5

--// Current FOV
local currentFOV = camera.FieldOfView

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

        camera.FieldOfView = currentFOV
    end
end)

--// Keep the selected FOV if another local script changes it
camera:GetPropertyChangedSignal("FieldOfView"):Connect(function()
    if camera.FieldOfView ~= currentFOV then
        camera.FieldOfView = currentFOV
    end
end)

--// Handle camera replacement
workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    camera = workspace.CurrentCamera
    if camera then
        camera.FieldOfView = currentFOV

        camera:GetPropertyChangedSignal("FieldOfView"):Connect(function()
            if camera and camera.FieldOfView ~= currentFOV then
                camera.FieldOfView = currentFOV
            end
        end)
    end
end)
