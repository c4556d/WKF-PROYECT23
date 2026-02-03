-- ============================================
-- WALK FLING SCRIPT CON TOGGLE
-- ============================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

-- Variables del sistema
local WalkFling = {
    Enabled = false,
    Power = 2000, -- Poder del fling (ajustable)
    Connection = nil,
    OriginalVelocity = nil
}

-- ============================================
-- SISTEMA DE DETECCIÓN DE AMENAZAS
-- ============================================

local ThreatSystem = {
    Enabled = true,
    Threats = {}, -- {playerId = {data}}
    Logs = {}, -- Historial de amenazas
    MaxLogs = 50,
    ScanInterval = 0.5, -- Escanear cada 0.5 segundos
    LastScan = 0,
    SuspiciousAnimations = {
        "rbxassetid://111690502769166",
        "rbxassetid://134342887886590",
        "rbxassetid://126139435478017",
        "rbxassetid://92227508203606",
        "rbxassetid://121255258198847",
        "rbxassetid://114688907433947",
        "rbxassetid://121648245959914",
        "rbxassetid://76416889293101",
        "rbxassetid://113166804994920"
    },
    ActiveAttack = false,
    OriginalPosition = nil
}

-- Datos de jugadores rastreados
local TrackedPlayers = {} -- {userId = {character, rootPart, humanoid, lastPosition, animations}}

-- Función para verificar si una animación es sospechosa
local function IsSuspiciousAnimation(animationId)
    for _, susId in ipairs(ThreatSystem.SuspiciousAnimations) do
        if animationId == susId or animationId:find(susId:gsub("rbxassetid://", "")) then
            return true
        end
    end
    return false
end

-- Función para obtener animaciones activas de un jugador
local function GetActiveAnimations(humanoid)
    local activeAnims = {}
    
    if not humanoid or not humanoid:FindFirstChild("Animator") then
        return activeAnims
    end
    
    local animator = humanoid.Animator
    local tracks = animator:GetPlayingAnimationTracks()
    
    for _, track in ipairs(tracks) do
        if track.IsPlaying and track.Animation then
            local animId = track.Animation.AnimationId
            table.insert(activeAnims, animId)
        end
    end
    
    return activeAnims
end

-- Función para verificar si un jugador tiene animación sospechosa
local function HasSuspiciousAnimation(humanoid)
    local animations = GetActiveAnimations(humanoid)
    
    for _, animId in ipairs(animations) do
        if IsSuspiciousAnimation(animId) then
            return true, animId
        end
    end
    
    return false, nil
end

-- Función para calcular distancia entre dos posiciones
local function CalculateDistance(pos1, pos2)
    return (pos1 - pos2).Magnitude
end

-- Función para rastrear un jugador
local function TrackPlayer(player)
    if player == LP then return end -- No rastrear al usuario del script
    
    local character = player.Character
    if not character then return end
    
    local rootPart = character:FindFirstChild("HumanoidRootPart")
    local humanoid = character:FindFirstChild("Humanoid")
    
    if not rootPart or not humanoid then return end
    
    TrackedPlayers[player.UserId] = {
        player = player,
        character = character,
        rootPart = rootPart,
        humanoid = humanoid,
        lastPosition = rootPart.Position,
        animations = GetActiveAnimations(humanoid),
        closePlayerStart = nil, -- Tiempo en que empezó a estar cerca
        closePlayerId = nil -- ID del jugador cercano
    }
end

-- Función para registrar amenaza en logs
local function LogThreat(threat)
    table.insert(ThreatSystem.Logs, 1, {
        timestamp = os.time(),
        timeString = os.date("%H:%M:%S"),
        threat = threat,
        status = threat.status or "pending"
    })
    
    -- Mantener máximo de logs
    while #ThreatSystem.Logs > ThreatSystem.MaxLogs do
        table.remove(ThreatSystem.Logs)
    end
    
    print("[ThreatSystem] ⚠️ Nueva amenaza registrada:", threat.player1Name, "y", threat.player2Name)
end

-- Función para encontrar pares de jugadores cercanos
local function FindClosePlayers()
    local threats = {}
    
    for userId1, data1 in pairs(TrackedPlayers) do
        for userId2, data2 in pairs(TrackedPlayers) do
            if userId1 < userId2 then -- Evitar duplicados
                local distance = CalculateDistance(data1.rootPart.Position, data2.rootPart.Position)
                
                if distance < 4 then
                    -- Verificar animaciones sospechosas
                    local hasSus1, anim1 = HasSuspiciousAnimation(data1.humanoid)
                    local hasSus2, anim2 = HasSuspiciousAnimation(data2.humanoid)
                    
                    -- Crear clave única para este par
                    local pairKey = userId1 .. "_" .. userId2
                    
                    -- Verificar si ya estaban cerca
                    if not ThreatSystem.Threats[pairKey] then
                        -- Primera vez que están cerca
                        ThreatSystem.Threats[pairKey] = {
                            player1 = data1.player,
                            player2 = data2.player,
                            player1Name = data1.player.DisplayName or data1.player.Name,
                            player2Name = data2.player.DisplayName or data2.player.Name,
                            startTime = tick(),
                            distance = distance,
                            hasSuspiciousAnim1 = hasSus1,
                            hasSuspiciousAnim2 = hasSus2,
                            suspiciousAnim1 = anim1,
                            suspiciousAnim2 = anim2,
                            meetsRequirements = false,
                            missingRequirements = {}
                        }
                    else
                        -- Actualizar datos
                        local threat = ThreatSystem.Threats[pairKey]
                        threat.distance = distance
                        threat.hasSuspiciousAnim1 = hasSus1
                        threat.hasSuspiciousAnim2 = hasSus2
                        threat.suspiciousAnim1 = anim1
                        threat.suspiciousAnim2 = anim2
                        
                        local timeClose = tick() - threat.startTime
                        
                        -- Verificar requisitos
                        local missing = {}
                        local meetsAll = true
                        
                        -- Req 1: Distancia menor a 4 studs (ya cumplida)
                        -- Req 2: Al menos uno tiene animación sospechosa
                        if not hasSus1 and not hasSus2 then
                            table.insert(missing, "Ninguno tiene animación sospechosa")
                            meetsAll = false
                        end
                        
                        -- Req 3: Han estado pegados menos de 10 segundos (si pasan 10, es amenaza confirmada)
                        if timeClose >= 10 then
                            if meetsAll then
                                -- ✅ AMENAZA CONFIRMADA - EJECUTAR ATAQUE
                                threat.meetsRequirements = true
                                threat.status = "confirmed"
                                LogThreat(threat)
                                
                                -- Ejecutar neutralización
                                task.spawn(function()
                                    NeutralizeThreat(threat, pairKey)
                                end)
                            else
                                -- ❌ NO CUMPLE REQUISITOS - SOLO ALERTAR
                                threat.meetsRequirements = false
                                threat.missingRequirements = missing
                                threat.status = "incomplete"
                                LogThreat(threat)
                            end
                            
                            -- Remover de amenazas activas
                            ThreatSystem.Threats[pairKey] = nil
                        else
                            threat.missingRequirements = missing
                        end
                    end
                else
                    -- Ya no están cerca, resetear
                    local pairKey = userId1 .. "_" .. userId2
                    if ThreatSystem.Threats[pairKey] then
                        ThreatSystem.Threats[pairKey] = nil
                    end
                end
            end
        end
    end
end

-- Función para neutralizar amenaza
function NeutralizeThreat(threat, pairKey)
    if ThreatSystem.ActiveAttack then
        print("[ThreatSystem] ⚠️ Ya hay un ataque activo")
        return
    end
    
    ThreatSystem.ActiveAttack = true
    
    print("[ThreatSystem] 🔴 NEUTRALIZANDO AMENAZA:", threat.player1Name, "y", threat.player2Name)
    
    local character = LP.Character
    if not character then
        ThreatSystem.ActiveAttack = false
        return
    end
    
    local rootPart = character:FindFirstChild("HumanoidRootPart")
    if not rootPart then
        ThreatSystem.ActiveAttack = false
        return
    end
    
    -- Guardar posición original
    ThreatSystem.OriginalPosition = rootPart.CFrame
    
    -- Seleccionar target (jugador 1 por defecto)
    local targetPlayer = threat.player1
    local targetChar = targetPlayer.Character
    local targetRoot = targetChar and targetChar:FindFirstChild("HumanoidRootPart")
    
    if not targetRoot then
        targetPlayer = threat.player2
        targetChar = targetPlayer.Character
        targetRoot = targetChar and targetChar:FindFirstChild("HumanoidRootPart")
    end
    
    if not targetRoot then
        print("[ThreatSystem] ❌ No se pudo encontrar target")
        ThreatSystem.ActiveAttack = false
        return
    end
    
    -- Equipar todas las tools
    local equippedTools = {}
    for _, tool in ipairs(LP.Backpack:GetChildren()) do
        if tool:IsA("Tool") then
            pcall(function()
                tool.Parent = character
                table.insert(equippedTools, tool)
            end)
        end
    end
    
    -- Activar fling con poder 5000
    WalkFling.Power = 5000
    if not WalkFling.Enabled then
        EnableWalkFling()
    end
    
    -- Loop goto durante 5 segundos
    local attackStart = tick()
    local loopConnection

    loopConnection = RunService.Heartbeat:Connect(function()
        if tick() - attackStart >= 5 then
            -- Terminar ataque
            loopConnection:Disconnect()
            
            -- Volver a posición original
            if ThreatSystem.OriginalPosition then
                pcall(function()
                    rootPart.CFrame = ThreatSystem.OriginalPosition
                end)
            end
            
            -- Desequipar tools
            for _, tool in ipairs(equippedTools) do
                pcall(function()
                    tool.Parent = LP.Backpack
                end)
            end
            
            -- Actualizar log
            for i, log in ipairs(ThreatSystem.Logs) do
                if log.threat == threat then
                    log.status = "neutralized"
                    log.threat.status = "neutralized"
                    break
                end
            end
            
            ThreatSystem.ActiveAttack = false
            print("[ThreatSystem] ✅ Amenaza neutralizada")
            
            return
        end
        
        -- Teletransportarse al target
        if targetRoot and targetRoot.Parent then
            pcall(function()
                rootPart.CFrame = targetRoot.CFrame * CFrame.new(0, 0, 2)
            end)
        end
    end)
end

-- Función para activar Walk Fling
local function EnableWalkFling()
    if WalkFling.Enabled then return end
    
    local character = LP.Character
    if not character then 
        warn("[WalkFling] No character found")
        return false
    end
    
    local rootPart = character:FindFirstChild("HumanoidRootPart")
    local humanoid = character:FindFirstChild("Humanoid")
    
    if not rootPart or not humanoid then 
        warn("[WalkFling] Missing HumanoidRootPart or Humanoid")
        return false
    end
    
    -- Desactivar colisiones del torso (necesario para fling)
    for _, part in ipairs(character:GetDescendants()) do
        if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
            part.CanCollide = false
            part.Massless = true
        end
    end
    
    -- Guardar velocidad original
    WalkFling.OriginalVelocity = rootPart.AssemblyLinearVelocity
    
    -- Conexión principal del fling
    WalkFling.Connection = RunService.Heartbeat:Connect(function()
        if not character or not character.Parent then
            DisableWalkFling()
            return
        end
        
        local root = character:FindFirstChild("HumanoidRootPart")
        local hum = character:FindFirstChild("Humanoid")
        
        if not root or not hum then
            DisableWalkFling()
            return
        end
        
        -- Solo aplicar fling si el personaje se está moviendo
        if hum.MoveDirection.Magnitude > 0 then
            -- Calcular dirección del fling
            local direction = hum.MoveDirection
            
            -- Aplicar velocidad angular para el fling
            root.AssemblyAngularVelocity = Vector3.new(0, WalkFling.Power, 0)
            
            -- Mantener velocidad lineal estable
            root.AssemblyLinearVelocity = Vector3.new(
                direction.X * 16, -- Velocidad de caminata normal
                root.AssemblyLinearVelocity.Y,
                direction.Z * 16
            )
        else
            -- Si no se mueve, resetear velocidad angular
            root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
        end
        
        -- Mantener el personaje en posición vertical
        root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, math.rad(root.CFrame:ToEulerAnglesXYZ()), 0)
    end)
    
    WalkFling.Enabled = true
    print("[WalkFling] ✅ Activated | Power:", WalkFling.Power)
    return true
end

-- Función para desactivar Walk Fling
local function DisableWalkFling()
    if not WalkFling.Enabled then return end
    
    -- Desconectar el loop
    if WalkFling.Connection then
        WalkFling.Connection:Disconnect()
        WalkFling.Connection = nil
    end
    
    local character = LP.Character
    if character then
        local rootPart = character:FindFirstChild("HumanoidRootPart")
        
        if rootPart then
            -- Resetear velocidades
            rootPart.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
            rootPart.AssemblyLinearVelocity = WalkFling.OriginalVelocity or Vector3.new(0, 0, 0)
        end
        
        -- Reactivar colisiones
        for _, part in ipairs(character:GetDescendants()) do
            if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
                part.CanCollide = true
                part.Massless = false
            end
        end
    end
    
    WalkFling.Enabled = false
    print("[WalkFling] ❌ Deactivated")
end

-- Toggle (activar/desactivar)
local function ToggleWalkFling()
    if WalkFling.Enabled then
        DisableWalkFling()
        return false
    else
        return EnableWalkFling()
    end
end

-- ============================================
-- UI SIMPLE PARA CONTROLAR WALK FLING
-- ============================================

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "WalkFlingUI"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

-- Limpiar UI antigua si existe
if game:GetService("CoreGui"):FindFirstChild("WalkFlingUI") then
    game:GetService("CoreGui"):FindFirstChild("WalkFlingUI"):Destroy()
end

ScreenGui.Parent = game:GetService("CoreGui")

-- Frame contenedor
local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.new(0, 200, 0, 120)
MainFrame.Position = UDim2.new(0.5, -100, 0.8, -60)
MainFrame.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
MainFrame.BorderSizePixel = 0
MainFrame.Parent = ScreenGui

local Corner = Instance.new("UICorner")
Corner.CornerRadius = UDim.new(0, 12)
Corner.Parent = MainFrame

-- Título
local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, 0, 0, 35)
Title.Position = UDim2.new(0, 0, 0, 0)
Title.BackgroundTransparency = 1
Title.Text = "⚡ WALK FLING"
Title.TextColor3 = Color3.fromRGB(100, 200, 255)
Title.Font = Enum.Font.GothamBold
Title.TextSize = 16
Title.Parent = MainFrame

-- Botón Toggle
local ToggleButton = Instance.new("TextButton")
ToggleButton.Name = "ToggleButton"
ToggleButton.Size = UDim2.new(0.85, 0, 0, 40)
ToggleButton.Position = UDim2.new(0.075, 0, 0.4, 0)
ToggleButton.BackgroundColor3 = Color3.fromRGB(90, 90, 95)
ToggleButton.Text = "❌ DISABLED"
ToggleButton.TextColor3 = Color3.fromRGB(255, 255, 255)
ToggleButton.Font = Enum.Font.GothamBold
ToggleButton.TextSize = 14
ToggleButton.Parent = MainFrame

local ButtonCorner = Instance.new("UICorner")
ButtonCorner.CornerRadius = UDim.new(0, 8)
ButtonCorner.Parent = ToggleButton

-- Slider de poder
local PowerLabel = Instance.new("TextLabel")
PowerLabel.Size = UDim2.new(1, 0, 0, 20)
PowerLabel.Position = UDim2.new(0, 0, 0.75, 0)
PowerLabel.BackgroundTransparency = 1
PowerLabel.Text = "Power: " .. WalkFling.Power
PowerLabel.TextColor3 = Color3.fromRGB(180, 180, 185)
PowerLabel.Font = Enum.Font.Gotham
PowerLabel.TextSize = 11
PowerLabel.Parent = MainFrame

-- Botones de ajuste de poder
local PowerDownButton = Instance.new("TextButton")
PowerDownButton.Size = UDim2.new(0.2, 0, 0, 25)
PowerDownButton.Position = UDim2.new(0.075, 0, 0.87, 0)
PowerDownButton.BackgroundColor3 = Color3.fromRGB(200, 70, 70)
PowerDownButton.Text = "-"
PowerDownButton.TextColor3 = Color3.fromRGB(255, 255, 255)
PowerDownButton.Font = Enum.Font.GothamBold
PowerDownButton.TextSize = 16
PowerDownButton.Parent = MainFrame

local PowerDownCorner = Instance.new("UICorner")
PowerDownCorner.CornerRadius = UDim.new(0, 6)
PowerDownCorner.Parent = PowerDownButton

local PowerUpButton = Instance.new("TextButton")
PowerUpButton.Size = UDim2.new(0.2, 0, 0, 25)
PowerUpButton.Position = UDim2.new(0.725, 0, 0.87, 0)
PowerUpButton.BackgroundColor3 = Color3.fromRGB(70, 200, 120)
PowerUpButton.Text = "+"
PowerUpButton.TextColor3 = Color3.fromRGB(255, 255, 255)
PowerUpButton.Font = Enum.Font.GothamBold
PowerUpButton.TextSize = 16
PowerUpButton.Parent = MainFrame

-- ============================================
-- CONTENIDO PRINCIPAL - TABS
-- ============================================

-- Fling Content (TAB 1) - Contenido existente
local FlingContent = Instance.new("Frame")
FlingContent.Name = "FlingContent"
FlingContent.Size = UDim2.new(1, -20, 1, -110)
FlingContent.Position = UDim2.new(0, 10, 0, 100)
FlingContent.BackgroundTransparency = 1
FlingContent.Visible = true
FlingContent.Parent = MainFrame

-- Stats Label
local StatsLabel = Instance.new("TextLabel")
StatsLabel.Name = "StatsLabel"
StatsLabel.Size = UDim2.new(1, 0, 0, 40)
StatsLabel.Position = UDim2.new(0, 0, 0, 0)
StatsLabel.BackgroundTransparency = 1
StatsLabel.Text = "📊 Threat System\nActive: " .. tostring(#ThreatSystem.Threats) .. " | Logs: " .. tostring(#ThreatSystem.Logs)
StatsLabel.TextColor3 = Color3.fromRGB(180, 180, 185)
StatsLabel.Font = Enum.Font.Gotham
StatsLabel.TextSize = 10
StatsLabel.TextWrapped = true
StatsLabel.TextYAlignment = Enum.TextYAlignment.Top
StatsLabel.Parent = FlingContent

-- ============================================
-- LOGS CONTENT (TAB 2) - VERSION COMPLETA
-- ============================================

local LogsContent = Instance.new("Frame")
LogsContent.Name = "LogsContent"
LogsContent.Size = UDim2.new(1, -20, 1, -110)
LogsContent.Position = UDim2.new(0, 10, 0, 100)
LogsContent.BackgroundTransparency = 1
LogsContent.Visible = false
LogsContent.Parent = MainFrame

print("✅ LogsContent creado")

-- Scroll Frame para logs
local LogsScroll = Instance.new("ScrollingFrame")
LogsScroll.Name = "LogsScroll"
LogsScroll.Size = UDim2.new(1, 0, 1, -50)
LogsScroll.Position = UDim2.new(0, 0, 0, 0)
LogsScroll.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
LogsScroll.BorderSizePixel = 0
LogsScroll.ScrollBarThickness = 4
LogsScroll.ScrollBarImageColor3 = Color3.fromRGB(100, 200, 255)
LogsScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
LogsScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y -- NUEVO: Auto-resize
LogsScroll.Parent = LogsContent

print("✅ LogsScroll creado")

local LogsScrollCorner = Instance.new("UICorner")
LogsScrollCorner.CornerRadius = UDim.new(0, 8)
LogsScrollCorner.Parent = LogsScroll

local LogsLayout = Instance.new("UIListLayout")
LogsLayout.Padding = UDim.new(0, 5)
LogsLayout.SortOrder = Enum.SortOrder.LayoutOrder
LogsLayout.Parent = LogsScroll

-- Padding interno
local LogsPadding = Instance.new("UIPadding")
LogsPadding.PaddingTop = UDim.new(0, 5)
LogsPadding.PaddingBottom = UDim.new(0, 5)
LogsPadding.PaddingLeft = UDim.new(0, 5)
LogsPadding.PaddingRight = UDim.new(0, 5)
LogsPadding.Parent = LogsScroll

-- Label cuando no hay logs
local NoLogsLabel = Instance.new("TextLabel")
NoLogsLabel.Name = "NoLogsLabel"
NoLogsLabel.Size = UDim2.new(1, 0, 1, -50)
NoLogsLabel.Position = UDim2.new(0, 0, 0, 0)
NoLogsLabel.BackgroundTransparency = 1
NoLogsLabel.Text = "📋 No hay registros\n\nEl sistema detectará amenazas automáticamente"
NoLogsLabel.TextColor3 = Color3.fromRGB(120, 120, 125)
NoLogsLabel.Font = Enum.Font.Gotham
NoLogsLabel.TextSize = 12
NoLogsLabel.TextWrapped = true
NoLogsLabel.Visible = true
NoLogsLabel.Parent = LogsContent

-- Botón Clear Logs
local ClearLogsButton = Instance.new("TextButton")
ClearLogsButton.Name = "ClearLogsButton"
ClearLogsButton.Size = UDim2.new(1, 0, 0, 40)
ClearLogsButton.Position = UDim2.new(0, 0, 1, -40)
ClearLogsButton.BackgroundColor3 = Color3.fromRGB(200, 70, 70)
ClearLogsButton.Text = "🗑️ CLEAR LOGS"
ClearLogsButton.TextColor3 = Color3.fromRGB(255, 255, 255)
ClearLogsButton.Font = Enum.Font.GothamBold
ClearLogsButton.TextSize = 12
ClearLogsButton.Parent = LogsContent

local ClearLogsCorner = Instance.new("UICorner")
ClearLogsCorner.CornerRadius = UDim.new(0, 8)
ClearLogsCorner.Parent = ClearLogsButton

print("✅ ClearLogsButton creado")

-- ============================================
-- TABS BUTTONS
-- ============================================

local TabsContainer = Instance.new("Frame")
TabsContainer.Name = "TabsContainer"
TabsContainer.Size = UDim2.new(1, 0, 0, 30)
TabsContainer.Position = UDim2.new(0, 0, 0, 35)
TabsContainer.BackgroundTransparency = 1
TabsContainer.Parent = MainFrame

local TabsContainerCorner = Instance.new("UICorner")
TabsContainerCorner.CornerRadius = UDim.new(0, 8)
TabsContainerCorner.Parent = TabsContainer

local TabsLayout = Instance.new("UIListLayout")
TabsLayout.FillDirection = Enum.FillDirection.Horizontal
TabsLayout.Padding = UDim.new(0, 2)
TabsLayout.Parent = TabsContainer

-- Tab Fling
local FlingTab = Instance.new("TextButton")
FlingTab.Name = "FlingTab"
FlingTab.Size = UDim2.new(0.5, -1, 1, 0)
FlingTab.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
FlingTab.Text = "⚡ FLING"
FlingTab.TextColor3 = Color3.fromRGB(200, 200, 200)
FlingTab.Font = Enum.Font.GothamBold
FlingTab.TextSize = 12
FlingTab.Parent = TabsContainer

local FlingTabCorner = Instance.new("UICorner")
FlingTabCorner.CornerRadius = UDim.new(0, 8)
FlingTabCorner.Parent = FlingTab

-- Tab Logs
local LogsTab = Instance.new("TextButton")
LogsTab.Name = "LogsTab"
LogsTab.Size = UDim2.new(0.5, -1, 1, 0)
LogsTab.BackgroundColor3 = Color3.fromRGB(50, 50, 55)
LogsTab.Text = "📋 LOGS"
LogsTab.TextColor3 = Color3.fromRGB(150, 150, 150)
LogsTab.Font = Enum.Font.GothamBold
LogsTab.TextSize = 12
LogsTab.Parent = TabsContainer

local LogsTabCorner = Instance.new("UICorner")
LogsTabCorner.CornerRadius = UDim.new(0, 8)
LogsTabCorner.Parent = LogsTab

-- ============================================
-- FUNCIONES DE ACTUALIZACIÓN
-- ============================================

-- Función para actualizar estadísticas
local function UpdateStats()
    StatsLabel.Text = "📊 Threat System\nActive: " .. tostring(#ThreatSystem.Threats) .. " | Logs: " .. tostring(#ThreatSystem.Logs)
end

-- Función para crear entradas de log
local function CreateLogEntry(logData)
    local logEntry = Instance.new("Frame")
    logEntry.Name = "LogEntry"
    logEntry.Size = UDim2.new(1, 0, 0, 80) -- Aumentado para más información
    logEntry.BackgroundColor3 = Color3.fromRGB(35, 35, 40)
    logEntry.BorderSizePixel = 0
    logEntry.Parent = LogsScroll

    local logCorner = Instance.new("UICorner")
    logCorner.CornerRadius = UDim.new(0, 6)
    logCorner.Parent = logEntry

    -- Layout para contenido del log
    local logLayout = Instance.new("UIListLayout")
    logLayout.Padding = UDim.new(0, 2)
    logLayout.SortOrder = Enum.SortOrder.LayoutOrder
    logLayout.Parent = logEntry

    -- Padding para el log
    local logPadding = Instance.new("UIPadding")
    logPadding.PaddingTop = UDim.new(0, 5)
    logPadding.PaddingBottom = UDim.new(0, 5)
    logPadding.PaddingLeft = UDim.new(0, 5)
    logPadding.PaddingRight = UDim.new(0, 5)
    logPadding.Parent = logEntry

    -- Header con info básica
    local headerLabel = Instance.new("TextLabel")
    headerLabel.Name = "HeaderLabel"
    headerLabel.Size = UDim2.new(1, 0, 0, 20)
    headerLabel.BackgroundTransparency = 1
    headerLabel.Text = "[" .. logData.timeString .. "] " .. logData.threat.player1Name .. " ↔ " .. logData.threat.player2Name
    headerLabel.TextColor3 = Color3.fromRGB(200, 200, 100) -- Amarillo para visibilidad
    headerLabel.Font = Enum.Font.GothamBold
    headerLabel.TextSize = 11
    headerLabel.TextXAlignment = Enum.TextXAlignment.Left
    headerLabel.Parent = logEntry

    -- Status detallado
    local statusLabel = Instance.new("TextLabel")
    statusLabel.Name = "StatusLabel"
    statusLabel.Size = UDim2.new(1, 0, 0, 15)
    statusLabel.BackgroundTransparency = 1
    statusLabel.Text = "Status: " .. (logData.status or "unknown")
    statusLabel.TextColor3 = Color3.fromRGB(150, 200, 150)
    statusLabel.Font = Enum.Font.Gotham
    statusLabel.TextSize = 9
    statusLabel.TextXAlignment = Enum.TextXAlignment.Left
    statusLabel.Parent = logEntry

    -- Distancia
    local distanceLabel = Instance.new("TextLabel")
    distanceLabel.Name = "DistanceLabel"
    distanceLabel.Size = UDim2.new(1, 0, 0, 15)
    distanceLabel.BackgroundTransparency = 1
    distanceLabel.Text = "Distance: " .. string.format("%.2f", logData.threat.distance or 0) .. " studs"
    distanceLabel.TextColor3 = Color3.fromRGB(150, 180, 220)
    distanceLabel.Font = Enum.Font.Gotham
    distanceLabel.TextSize = 9
    distanceLabel.TextXAlignment = Enum.TextXAlignment.Left
    distanceLabel.Parent = logEntry

    -- Requisitos faltantes o cumplidos
    local reqsLabel = Instance.new("TextLabel")
    reqsLabel.Name = "ReqsLabel"
    reqsLabel.Size = UDim2.new(1, 0, 0, 20)
    reqsLabel.BackgroundTransparency = 1
    reqsLabel.Text = "Missing: " .. (logData.threat.missingRequirements and table.concat(logData.threat.missingRequirements, ", ") or "None")
    reqsLabel.TextColor3 = Color3.fromRGB(220, 150, 150)
    reqsLabel.Font = Enum.Font.Gotham
    reqsLabel.TextSize = 9
    reqsLabel.TextWrapped = true
    reqsLabel.TextXAlignment = Enum.TextXAlignment.Left
    reqsLabel.Parent = logEntry

    -- Cambiar color según estado
    if logData.status == "confirmed" then
        headerLabel.TextColor3 = Color3.fromRGB(255, 100, 100) -- Rojo para confirmado
        statusLabel.TextColor3 = Color3.fromRGB(255, 150, 150)
    elseif logData.status == "neutralized" then
        headerLabel.TextColor3 = Color3.fromRGB(100, 255, 150) -- Verde para neutralizado
        statusLabel.TextColor3 = Color3.fromRGB(150, 255, 150)
    end
end

-- Función para actualizar todos los logs
local function UpdateLogs()
    -- Limpiar logs anteriores
    for _, child in ipairs(LogsScroll:GetChildren()) do
        if child:IsA("Frame") and child.Name == "LogEntry" then
            child:Destroy()
        end
    end
    
    -- Mostrar/ocultar mensaje "No hay logs"
    if #ThreatSystem.Logs == 0 then
        NoLogsLabel.Visible = true
        LogsScroll.Visible = false
    else
        NoLogsLabel.Visible = false
        LogsScroll.Visible = true
        
        -- Crear entries para cada log
        for _, logData in ipairs(ThreatSystem.Logs) do
            CreateLogEntry(logData)
        end
    end
    
    print("📋 Logs actualizados. Total:", #ThreatSystem.Logs)
end

-- Función para actualizar UI completa
local function UpdateUI()
    if WalkFling.Enabled then
        ToggleButton.Text = "✅ ENABLED"
        ToggleButton.BackgroundColor3 = Color3.fromRGB(60, 180, 100)
    else
        ToggleButton.Text = "❌ DISABLED"
        ToggleButton.BackgroundColor3 = Color3.fromRGB(90, 90, 95)
    end
    PowerLabel.Text = "Power: " .. WalkFling.Power
    
    -- Actualizar también stats y logs
    UpdateStats()
    UpdateLogs()
end

-- Eventos de tabs
FlingTab.MouseButton1Click:Connect(function()
    FlingTab.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
    FlingTab.TextColor3 = Color3.fromRGB(200, 200, 200)
    LogsTab.BackgroundColor3 = Color3.fromRGB(50, 50, 55)
    LogsTab.TextColor3 = Color3.fromRGB(150, 150, 150)
    FlingContent.Visible = true
    LogsContent.Visible = false
end)

LogsTab.MouseButton1Click:Connect(function()
    LogsTab.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
    LogsTab.TextColor3 = Color3.fromRGB(200, 200, 200)
    FlingTab.BackgroundColor3 = Color3.fromRGB(50, 50, 55)
    FlingTab.TextColor3 = Color3.fromRGB(150, 150, 150)
    LogsContent.Visible = true
    FlingContent.Visible = false
    UpdateLogs() -- Actualizar logs cuando se muestre la pestaña
end)

-- Evento clear logs
ClearLogsButton.MouseButton1Click:Connect(function()
    ThreatSystem.Logs = {}
    UpdateLogs()
    print("🗑️ Logs cleared")
end)

-- Eventos de botones
ToggleButton.MouseButton1Click:Connect(function()
    ToggleWalkFling()
    UpdateUI()
end)

PowerDownButton.MouseButton1Click:Connect(function()
    WalkFling.Power = math.max(500, WalkFling.Power - 500)
    UpdateUI()
end)

PowerUpButton.MouseButton1Click:Connect(function()
    WalkFling.Power = math.min(10000, WalkFling.Power + 500)
    UpdateUI()
end)

-- Hacer el frame arrastrable
local dragging, dragInput, dragStart, startPos

MainFrame.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = MainFrame.Position
        
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false
            end
        end)
    end
end)

MainFrame.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        dragInput = input
    end
end)

game:GetService("UserInputService").InputChanged:Connect(function(input)
    if input == dragInput and dragging then
        local delta = input.Position - dragStart
        MainFrame.Position = UDim2.new(
            startPos.X.Scale,
            startPos.X.Offset + delta.X,
            startPos.Y.Scale,
            startPos.Y.Offset + delta.Y
        )
    end
end)

-- Limpiar al morir o resetear
LP.CharacterAdded:Connect(function()
    task.wait(1) -- Esperar a que cargue el personaje
    if WalkFling.Enabled then
        DisableWalkFling()
        UpdateUI()
    end
end)

-- ============================================
-- SISTEMA DE ESCANEADO AUTOMÁTICO
-- ============================================

-- Conectar el sistema de escaneo
game:GetService("RunService").Heartbeat:Connect(function()
    if ThreatSystem.Enabled then
        local now = tick()
        if now - ThreatSystem.LastScan >= ThreatSystem.ScanInterval then
            ThreatSystem.LastScan = now
            
            -- Rastrear jugadores existentes
            for _, player in ipairs(Players:GetPlayers()) do
                if player ~= LP and player.Character then
                    TrackPlayer(player)
                end
            end
            
            -- Encontrar jugadores cercanos
            FindClosePlayers()
            
            -- Actualizar UI
            UpdateUI()
        end
    end
end)

-- ============================================
-- DEBUG Y VERIFICACIÓN DE UI
-- ============================================

print("=== THREAT SYSTEM DEBUG ===")
print("MainFrame exists:", MainFrame ~= nil)
print("FlingContent exists:", FlingContent ~= nil)
print("LogsContent exists:", LogsContent ~= nil)
print("LogsScroll exists:", LogsScroll ~= nil)
print("FlingContent visible:", FlingContent.Visible)
print("LogsContent visible:", LogsContent.Visible)
print("===========================")

-- Forzar que LogsContent esté correctamente configurado
if LogsContent then
    LogsContent.Size = UDim2.new(1, -20, 1, -110)
    LogsContent.Position = UDim2.new(0, 10, 0, 100)
    LogsContent.BackgroundTransparency = 1
    LogsContent.Visible = false -- Empieza oculto (tab fling es default)
    
    print("✅ LogsContent configurado correctamente")
end

if LogsScroll then
    LogsScroll.Size = UDim2.new(1, 0, 1, -50)
    LogsScroll.Position = UDim2.new(0, 0, 0, 0)
    LogsScroll.Visible = true
    
    print("✅ LogsScroll configurado correctamente")
end

-- Test: Crear un log de prueba para verificar
task.wait(2)
print("Creando log de prueba...")

local testLog = {
    timestamp = os.time(),
    timeString = os.date("%H:%M:%S"),
    threat = {
        player1Name = "TestPlayer1",
        player2Name = "TestPlayer2",
        distance = 3.5,
        missingRequirements = {"Sin animación sospechosa"},
        status = "incomplete"
    },
    status = "incomplete"
}

table.insert(ThreatSystem.Logs, testLog)
UpdateLogs()

print("✅ Log de prueba creado. Cambia al tab LOGS para verlo.")

print("[WalkFling] ✅ Script loaded")
print("[WalkFling] Use the UI to toggle on/off")
print("[WalkFling] Adjust power with +/- buttons (500-10000)")
