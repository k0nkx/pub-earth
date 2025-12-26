local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

-- Settings Table
local Settings = {
    Orbit = {
        Radius = 50,
        Speed = 1.2
    },
    Wall = {
        Width = 9,
        Height = 9,
        Distance = 18,
        BlocksNeeded = 9 * 9
    },
    Laser = {
        BuildDistance = 1700,
        HeightOffset = 15,
        BuildInterval = 0.25
    },
    Dome = {
        Radius = 15,
        Segments = 20
    },
    Part = {
        Size = 2.5
    }
}

-- Player references
local player = Players.LocalPlayer
local character = player.Character or player.CharacterAdded:Wait()
local hrp = character:WaitForChild("HumanoidRootPart")

-- Aircraft reference
local aircraft = workspace[player.Name .. " Aircraft"]
if not aircraft then warn("Aircraft not found") return end

-- State management
local orbiting = false
local wallMode = false
local laserBuilding = false
local emergencyDomeActive = false
local mouseDomeActive = false
local allParts = {}
local physicsControllers = {}
local wallParts = {}
local lastWallUpdate = 0
local WALL_UPDATE_INTERVAL = 0.1
local lastLaserBuildTime = 0
local laserParts = {}
local emergencyDomeParts = {}
local mouseDomeParts = {}

local function getNearbyParts()
    local parts = {}
    for _, part in ipairs(aircraft:GetDescendants()) do
        if part.Name == "BlockStd" and part:IsA("BasePart") then
            part.Anchored = false
            part.CanCollide = true
            table.insert(parts, part)
        end
    end
    return parts
end

local function initPhysics(part)
    for _, controller in ipairs(part:GetChildren()) do
        if controller:IsA("BodyPosition") or controller:IsA("BodyGyro") then controller:Destroy() end
    end
    local bp = Instance.new("BodyPosition")
    bp.P = 12000
    bp.D = 1200
    bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
    bp.Position = part.Position
    bp.Parent = part
    local bg = Instance.new("BodyGyro")
    bg.P = 10000
    bg.D = 800
    bg.MaxTorque = Vector3.new(math.huge, math.huge, math.huge)
    bg.CFrame = part.CFrame
    bg.Parent = part
    physicsControllers[part] = {bp = bp, bg = bg}
    return bp, bg
end

local function initLaserPhysics(part)
    for _, controller in ipairs(part:GetChildren()) do
        if controller:IsA("BodyPosition") or controller:IsA("BodyGyro") then controller:Destroy() end
    end
    local bp = Instance.new("BodyPosition")
    bp.P = 5000
    bp.D = 500
    bp.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
    bp.Position = part.Position
    bp.Parent = part
    physicsControllers[part] = {bp = bp}
    return bp
end

local function isValidPart(part)
    return part and part.Parent and part:IsDescendantOf(workspace)
end

local function getMousePosition()
    local camera = workspace.CurrentCamera
    if not camera then return nil end
    local mouse = player:GetMouse()
    local unitRay = camera:ViewportPointToRay(mouse.X, mouse.Y)
    local ray = Ray.new(unitRay.Origin, unitRay.Direction * Settings.Laser.BuildDistance)
    local hitPart, hitPosition = workspace:FindPartOnRay(ray, character)
    return hitPosition or (unitRay.Origin + unitRay.Direction * Settings.Laser.BuildDistance)
end

local function buildDome(center, isEmergencyDome)
    local partsToUse = {}
    for _, part in ipairs(allParts) do
        if not table.find(wallParts, part) and not table.find(laserParts, part) and 
           not table.find(emergencyDomeParts, part) and not table.find(mouseDomeParts, part) and 
           isValidPart(part) then
            table.insert(partsToUse, part)
        end
    end
    
    local partIndex = 1
    for i = 1, Settings.Dome.Segments do
        local phi = math.pi * (i/Settings.Dome.Segments)
        for j = 1, Settings.Dome.Segments do
            local theta = 2 * math.pi * (j/Settings.Dome.Segments)
            local x = Settings.Dome.Radius * math.sin(phi) * math.cos(theta)
            local y = Settings.Dome.Radius * math.cos(phi)
            local z = Settings.Dome.Radius * math.sin(phi) * math.sin(theta)
            if y > 0 and partIndex <= #partsToUse then
                local part = partsToUse[partIndex]
                local bp = initLaserPhysics(part)
                bp.Position = center + Vector3.new(x, y, z)
                part.Anchored = false
                part.CanCollide = true
                if isEmergencyDome then
                    table.insert(emergencyDomeParts, part)
                else
                    table.insert(mouseDomeParts, part)
                end
                partIndex = partIndex + 1
            end
        end
    end
end

local function removeDomes()
    for _, part in ipairs(emergencyDomeParts) do
        if isValidPart(part) then
            if physicsControllers[part] then physicsControllers[part].bp:Destroy() physicsControllers[part] = nil end
            part.Anchored = false
            initPhysics(part)
        end
    end
    for _, part in ipairs(mouseDomeParts) do
        if isValidPart(part) then
            if physicsControllers[part] then physicsControllers[part].bp:Destroy() physicsControllers[part] = nil end
            part.Anchored = false
            initPhysics(part)
        end
    end
    emergencyDomeParts = {}
    mouseDomeParts = {}
end

local function buildLaserLine(startPos, endPos)
    local direction = (endPos - startPos).Unit
    local distance = (endPos - startPos).Magnitude
    local numParts = math.floor(distance / Settings.Part.Size)
    for _, part in ipairs(laserParts) do
        if isValidPart(part) then
            if physicsControllers[part] then physicsControllers[part].bp:Destroy() physicsControllers[part] = nil end
            part.Anchored = false
            initPhysics(part)
        end
    end
    laserParts = {}
    for i = 0, numParts do
        local position = startPos + direction * (i * Settings.Part.Size)
        local availableParts = {}
        for _, part in ipairs(allParts) do
            if not table.find(wallParts, part) and not table.find(laserParts, part) and 
               not table.find(emergencyDomeParts, part) and not table.find(mouseDomeParts, part) and 
               isValidPart(part) then 
                table.insert(availableParts, part) 
            end
        end
        if #availableParts > 0 then
            local part = availableParts[1]
            table.insert(laserParts, part)
            part.Anchored = false
            part.CanCollide = true
            local bp = initLaserPhysics(part)
            bp.Position = position
        else break end
    end
end

local function updateWallPosition()
    if not wallMode then return end
    local camera = workspace.CurrentCamera
    if not camera then return end
    local lookVector = camera.CFrame.LookVector
    local forward = Vector3.new(lookVector.X, 0, lookVector.Z).Unit
    local up = Vector3.new(0,1,0)
    local right = forward:Cross(up)
    local wallCenter = hrp.Position + forward * Settings.Wall.Distance
    local currentTime = tick()
    if currentTime - lastWallUpdate > WALL_UPDATE_INTERVAL then
        lastWallUpdate = currentTime
        local missingIndices = {}
        for i, part in ipairs(wallParts) do if not isValidPart(part) then table.insert(missingIndices, i) end end
        if #missingIndices > 0 then
            local availableParts = {}
            for _, part in ipairs(allParts) do if not table.find(wallParts, part) and isValidPart(part) then table.insert(availableParts, part) end end
            for _, index in ipairs(missingIndices) do if #availableParts > 0 then wallParts[index] = table.remove(availableParts, 1) else wallParts[index] = nil end end
            local newWallParts = {}
            for _, part in ipairs(wallParts) do if part then table.insert(newWallParts, part) end end
            wallParts = newWallParts
        end
    end
    local partIndex = 1
    for y = 0, Settings.Wall.Height-1 do
        for x = -(Settings.Wall.Width//2), Settings.Wall.Width//2 do
            if partIndex > #wallParts then break end
            local part = wallParts[partIndex]
            if isValidPart(part) then
                local controllers = physicsControllers[part]
                if controllers then
                    local xOffset = x * (Settings.Part.Size + 0.1)
                    local yOffset = y * (Settings.Part.Size + 0.1)
                    local position = wallCenter + right * xOffset + up * yOffset
                    controllers.bp.Position = position
                    controllers.bg.CFrame = CFrame.new(position, position + forward)
                end
            end
            partIndex = partIndex + 1
        end
    end
end

local function handleLaserBuilding()
    if not laserBuilding then return end
    local currentTime = tick()
    if currentTime - lastLaserBuildTime < Settings.Laser.BuildInterval then return end
    lastLaserBuildTime = currentTime
    local startPos = hrp.Position + Vector3.new(0, Settings.Laser.HeightOffset, 0)
    local endPos = getMousePosition()
    buildLaserLine(startPos, endPos)
end

local function toggleOrbit()
    orbiting = not orbiting
    wallMode = false
    laserBuilding = false
    emergencyDomeActive = false
    mouseDomeActive = false
    wallParts = {}
    removeDomes()
    if orbiting then
        allParts = getNearbyParts()
        for _, part in ipairs(allParts) do initPhysics(part) end
    else
        for part, controllers in pairs(physicsControllers) do controllers.bp:Destroy() if controllers.bg then controllers.bg:Destroy() end end
        physicsControllers = {}
    end
end

local function toggleWall()
    if not orbiting then return end
    wallMode = not wallMode
    laserBuilding = false
    emergencyDomeActive = false
    mouseDomeActive = false
    removeDomes()
    if wallMode then
        wallParts = {}
        local availableParts = {}
        for _, part in ipairs(allParts) do if isValidPart(part) then table.insert(availableParts, part) end end
        for i = 1, math.min(Settings.Wall.BlocksNeeded, #availableParts) do table.insert(wallParts, availableParts[i]) end
        if #wallParts < Settings.Wall.BlocksNeeded then warn("Not enough blocks for full wall (using "..#wallParts.." blocks)") end
    else wallParts = {} end
    updateWallPosition()
end

local function toggleEmergencyDome()
    if not orbiting then return end
    emergencyDomeActive = not emergencyDomeActive
    wallMode = false
    laserBuilding = false
    mouseDomeActive = false
    wallParts = {}
    removeDomes()
    if emergencyDomeActive then buildDome(hrp.Position, true) end
end

local function createStaticDomeAtMouse()
    if not orbiting then return end
    mouseDomeActive = true
    wallMode = false
    laserBuilding = false
    emergencyDomeActive = false
    wallParts = {}
    removeDomes()
    local mousePos = getMousePosition()
    if mousePos then buildDome(mousePos, false) end
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode == Enum.KeyCode.E then toggleOrbit()
    elseif input.KeyCode == Enum.KeyCode.Q and orbiting then toggleWall()
    elseif input.KeyCode == Enum.KeyCode.F and orbiting then 
        laserBuilding = true 
        wallMode = false 
        emergencyDomeActive = false
        mouseDomeActive = false
        wallParts = {} 
        removeDomes()
    elseif input.KeyCode == Enum.KeyCode.C and orbiting then toggleEmergencyDome()
    elseif input.KeyCode == Enum.KeyCode.X and orbiting then createStaticDomeAtMouse() end
end)

UserInputService.InputEnded:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode == Enum.KeyCode.F then
        laserBuilding = false
        for _, part in ipairs(laserParts) do
            if isValidPart(part) then
                if physicsControllers[part] then physicsControllers[part].bp:Destroy() physicsControllers[part] = nil end
                part.Anchored = false
                initPhysics(part)
            end
        end
        laserParts = {}
    end
end)

RunService.Heartbeat:Connect(function(dt)
    if not orbiting then return end
    local time = tick() * Settings.Orbit.Speed
    local orbitParts = {}
    for _, part in ipairs(allParts) do
        local isInUse = false
        for _, wallPart in ipairs(wallParts) do if part == wallPart then isInUse = true break end end
        if not isInUse then for _, laserPart in ipairs(laserParts) do if part == laserPart then isInUse = true break end end end
        if not isInUse then for _, emergencyPart in ipairs(emergencyDomeParts) do if part == emergencyPart then isInUse = true break end end end
        if not isInUse then for _, mousePart in ipairs(mouseDomeParts) do if part == mousePart then isInUse = true break end end end
        if not isInUse and isValidPart(part) then table.insert(orbitParts, part) end
    end
    local orbitCount = #orbitParts
    if orbitCount > 0 then
        local angleStep = (2 * math.pi) / orbitCount
        for i, part in ipairs(orbitParts) do
            local controllers = physicsControllers[part]
            if controllers then
                local angle = time + (i - 1) * angleStep
                local offset = Vector3.new(math.cos(angle) * Settings.Orbit.Radius, 0, math.sin(angle) * Settings.Orbit.Radius)
                controllers.bp.Position = hrp.Position + offset
                if controllers.bg then controllers.bg.CFrame = CFrame.new(part.Position, hrp.Position) end
            end
        end
    end
    if wallMode then updateWallPosition() end
    if laserBuilding then handleLaserBuilding() end
end)

player.CharacterAdded:Connect(function(newCharacter)
    character = newCharacter
    hrp = character:WaitForChild("HumanoidRootPart")
end)

local resetBindable = Instance.new("BindableEvent")
game:GetService("StarterGui"):SetCore("ResetButtonCallback", resetBindable)
resetBindable.Event:Connect(function()
    for part, controllers in pairs(physicsControllers) do controllers.bp:Destroy() if controllers.bg then controllers.bg:Destroy() end end
    physicsControllers = {}
    orbiting = false
    wallMode = false
    laserBuilding = false
    emergencyDomeActive = false
    mouseDomeActive = false
    wallParts = {}
    for _, part in ipairs(laserParts) do if isValidPart(part) then part:Destroy() end end
    for _, part in ipairs(emergencyDomeParts) do if isValidPart(part) then part:Destroy() end end
    for _, part in ipairs(mouseDomeParts) do if isValidPart(part) then part:Destroy() end end
    laserParts = {}
    emergencyDomeParts = {}
    mouseDomeParts = {}
end)
