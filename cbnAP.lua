--[[
    autoparryCBN_DefaultLoadout.lua
    CBN - compact DeathBall utility suite (default loadout edition).

    Starts enabled: Auto Parry (Adaptive Range, Auto Curve UP, SmartParry),
    Auto Ready, AutoRejoin (New server, 1h 15m timer, minimum 3 players,
    1000+ wins), Auto Walk (Follow Ball), Walk Speed (Custom 51).

    Runtime log:
      * Fixed file: CBN_RuntimeLog_DefaultLoadout.txt in the executor workspace.
      * The file is rewritten from the start on every script execution.
      * Each line is flushed at once so the last line survives a freeze.
      * If file writes are not available, lines go to the console as [CBN-LOG].

    Combat
      * Auto Parry (one merged engine: hook tracking, prediction, cooldown)
      * Parry distance, Adaptive Range (ping/FPS), Blatant, Auto Curve,
        Fast Clash (hardcoded), SmartParry (Ability Guard/Clash Breaker/Auto Ability)
    Player
      * Auto Ready, Freeze, Phase (walls / ground / both),
        AutoRejoin (exact server / closest-region new server)
    Movement
      * Auto Walk, Walk Speed (reset-proof), Y Lock
    Other
      * Name Tags, Players, Saved Positions, Auto Play (Yes / Agree prompts)

    The CBN launcher is draggable and toggles the window. Only the header
    grip drags the window; every page and tab list scrolls with touch.
]]

--==== Runtime log ====--
-- Detailed runtime log in one fixed file (rewritten on every execution).
-- Each line is flushed at once so the last line survives a freeze or crash.
-- This is global (not local) to keep the main chunk under Luau's 200
-- local-register limit.
RuntimeLog = {}
do
    local writeFn, appendFn
    pcall(function() writeFn = writefile end)
    pcall(function() appendFn = appendfile end)
    if type(writeFn) ~= "function" then
        pcall(function() writeFn = write_file end)
    end
    if type(appendFn) ~= "function" then
        pcall(function() appendFn = append_file end)
    end
    if type(writeFn) ~= "function" or type(appendFn) ~= "function" then
        local okEnv, env = pcall(function() return getgenv and getgenv() or nil end)
        if not okEnv or type(env) ~= "table" then env = _G end
        if type(env) == "table" then
            if type(writeFn) ~= "function" and type(env.writefile) == "function" then
                writeFn = env.writefile
            elseif type(writeFn) ~= "function" and type(env.write_file) == "function" then
                writeFn = env.write_file
            end
            if type(appendFn) ~= "function" and type(env.appendfile) == "function" then
                appendFn = env.appendfile
            elseif type(appendFn) ~= "function" and type(env.append_file) == "function" then
                appendFn = env.append_file
            end
        end
    end

    local stamp = tostring(os.time())
    pcall(function()
        stamp = DateTime.now():FormatLocalTime("YYYYMMDD_HHMMSS", "local")
    end)
    -- One fixed log file. Every execution rewrites it from the start.
    RuntimeLog.Path = "CBN_RuntimeLog_DefaultLoadout.txt"
    RuntimeLog.Start = os.clock()
    RuntimeLog.Full = ""
    RuntimeLog.NewCount = 0
    RuntimeLog.Stage = "boot"
    RuntimeLog.WriteFn = writeFn
    RuntimeLog.AppendFn = appendFn

    local header = string.format(
        "-- CBN runtime log | place=%s | job=%s | start=%s | rewritten each execution\n",
        tostring(game.PlaceId or 0), tostring(game.JobId or ""), stamp)
    RuntimeLog.Full = header
    local seeded = false
    -- Try writefile first so the previous run's log is replaced, not appended.
    if writeFn then
        seeded = pcall(writeFn, RuntimeLog.Path, header)
        if not seeded then RuntimeLog.WriteFn = nil end
    end
    if not seeded and appendFn then
        seeded = pcall(appendFn, RuntimeLog.Path, "\n" .. header)
        if not seeded then RuntimeLog.AppendFn = nil end
    end

    function RuntimeLog.Log(tag, message)
        local elapsed = os.clock() - RuntimeLog.Start
        local line = string.format("[%8.3f] %-10s | %s",
            elapsed, tostring(tag or "LOG"), tostring(message or ""))
        RuntimeLog.Full = RuntimeLog.Full .. line .. "\n"
        local written = false
        if RuntimeLog.AppendFn then
            local ok = pcall(RuntimeLog.AppendFn, RuntimeLog.Path, line .. "\n")
            if ok then
                written = true
            else
                RuntimeLog.AppendFn = nil
            end
        end
        if not written and RuntimeLog.WriteFn then
            local ok = pcall(RuntimeLog.WriteFn, RuntimeLog.Path, RuntimeLog.Full)
            if ok then
                written = true
            else
                RuntimeLog.WriteFn = nil
            end
        end
        if not written then
            pcall(function() warn("[CBN-LOG] " .. line) end)
        end
    end

    function RuntimeLog.Error(tag, err)
        local now = os.clock()
        if now - (RuntimeLog.LastErrorAt or -10) < 1 then return end
        RuntimeLog.LastErrorAt = now
        RuntimeLog.Log("ERROR", tostring(tag) .. ": " .. tostring(err))
    end
end
RuntimeLog.Log("BOOT", "script chunk started; log=" .. tostring(RuntimeLog.Path))

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")

RuntimeLog.Log("BOOT", "services ready")
RuntimeLog.Log("ENV", "place=" .. tostring(game.PlaceId) .. " job=" .. tostring(game.JobId))
pcall(function() RuntimeLog.Log("ENV", "executor=" .. tostring(identifyexecutor())) end)
pcall(function() RuntimeLog.Log("ENV", "platform=" .. tostring(UserInputService:GetPlatform())) end)

RuntimeLog.Log("BOOT", "waiting for LocalPlayer")
local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    task.wait(0.1)
    LocalPlayer = Players.LocalPlayer
end
RuntimeLog.Log("BOOT", "LocalPlayer ready name=" .. tostring(LocalPlayer.Name)
    .. " userId=" .. tostring(LocalPlayer.UserId))
if game:IsLoaded() then
    RuntimeLog.Log("BOOT", "game already loaded")
else
    RuntimeLog.Log("BOOT", "waiting for game.Loaded")
    game.Loaded:Wait()
    RuntimeLog.Log("BOOT", "game.Loaded fired")
end

--==== Lifecycle ====--
local previous = _G.__AutoParryScratchV2
RuntimeLog.Log("LIFE", "previous instance type=" .. type(previous))
if type(previous) == "table" and type(previous.Stop) == "function" then
    RuntimeLog.Log("LIFE", "previous.Stop BEGIN")
    local okStop, stopErr = pcall(previous.Stop)
    RuntimeLog.Log("LIFE", "previous.Stop END ok=" .. tostring(okStop)
        .. " err=" .. tostring(stopErr))
    task.wait(0.05) -- let destroyed UI/connections flush cleanly
    RuntimeLog.Log("LIFE", "post-stop wait done")
else
    RuntimeLog.Log("LIFE", "no previous instance to stop")
end

local running = true
local connections = {}
local function connect(signal, fn)
    local c = signal:Connect(fn)
    connections[#connections + 1] = c
    return c
end
RuntimeLog.Log("GAME", "players in server=" .. tostring(#Players:GetPlayers())
    .. " hasCharacter=" .. tostring(LocalPlayer.Character ~= nil))
connect(LocalPlayer.CharacterAdded, function(ch)
    RuntimeLog.Log("GAME", "CharacterAdded " .. tostring(ch and ch.Name))
end)
connect(Players.PlayerAdded, function(plr)
    RuntimeLog.Log("GAME", "PlayerAdded " .. tostring(plr and plr.Name))
end)
connect(Players.PlayerRemoving, function(plr)
    RuntimeLog.Log("GAME", "PlayerRemoving " .. tostring(plr and plr.Name))
end)

--==== Config ====--
local Config = {
    AutoParry = true,
    ParryDistance = 14, -- studs, whole numbers
    Blatant = false,
    AdaptiveRange = true,
    SmartParry = true,

    AutoCurve = true,
    AutoCurveMode = "up", -- random | nearest | farthest | randomplayer | up
    AutoCurveGrace = 0.3,
    AutoCurvePitchMin = 6,
    AutoCurvePitchMax = 62,

    AbilityGuard = false,
    ClashBreaker = false,
    AutoAbility = false,
    ParryRangeRing = false,

    Disable3D = false,

    CloseRangeThreshold = 14,
    CooldownAware = true,

    AutoReady = true,
    ReadyPosition = Vector3.new(568.2, 284.7, -784.5),
    ReadyRate = 0.1,
    AutoReadyClamp = 1e6,

    AutoWalk = true,
    FollowBall = true,
    WalkSpeedOn = true,
    WalkSpeed = 51,
    YLock = false,
    YTarget = nil,

    Freeze = false,
    Noclip = false,
    PhaseMode = "walls", -- walls | ground | both
    AutoRejoin = true,
    AutoRejoinMode = "new", -- exact | new
    AutoRejoinDelayOn = true, -- wait before activating AutoRejoin
    AutoRejoinHours = 1,
    AutoRejoinMinutes = 15,
    AutoRejoinSeconds = 0,
    AutoRejoinMinPlayersOn = true, -- rejoin when other players drop below the minimum
    AutoRejoinMinPlayers = 3, -- 1..10, excludes the local player
    AutoRejoinMinWinsOn = true, -- rejoin when another player has enough wins
    AutoRejoinMinWins = 1000, -- minimum wins, excludes the local player
    NameTags = false,
    AutoPlay = false, -- auto-accept Yes / Agree question prompts

    FollowEnabled = false,
    FollowUserId = nil,
}
RuntimeLog.Log("CONFIG", "current defaults: AutoParry=" .. tostring(Config.AutoParry)
    .. " AutoReady=" .. tostring(Config.AutoReady)
    .. " AutoWalk=" .. tostring(Config.AutoWalk)
    .. " FollowBall=" .. tostring(Config.FollowBall)
    .. " AutoRejoin=" .. tostring(Config.AutoRejoin))

local SLIDER_MIN = 4
local SLIDER_MAX = 40
local ADAPTIVE_MAX_RADIUS = 50

-- Filled in by the engine / utility sections below. The UI only calls them.
local blatantReset = nil
local blatantRestore = nil
local autoCurveEnable = nil
local autoCurveOnParry = nil
local autoCurveCleanup = nil
local resetParryState = nil
local autoWalkReset = nil
local autoReadyRefresh = nil
local walkSpeedReset = nil
local yLockReset = nil
local freezeReset = nil
local noclipReset = nil
local autoRejoinForce = nil
local nameTagsReset = nil
local nameTagsRefresh = nil
local followReset = nil
local refreshPlayersUI = nil
local refreshPositionsUI = nil
local savedPositions = {}
local activePosition = nil
local disable3DApply = nil
local extraHooks = {}
do
    --==== Adaptive Range (ping + FPS based parry distance) ====--
    -- Ping anchors follow the requested curve: <=30 ms -> 15 studs,
    -- 100 ms -> 20 studs, 150 ms -> 25 studs, with linear interpolation between
    -- them and a capped linear extension for higher latency. Low FPS adds both
    -- extra radius and click-early lead time so slow frames still parry in time.
    local StatsService = nil
    pcall(function() StatsService = game:GetService("Stats") end)

    local adaptiveMetrics = {
        fps = 60,
        ping = 80,
        rawPing = 80,
        frames = 0,
        windowStart = os.clock(),
        nextPingAt = 0,
        infoAt = 0,
    }
    local pingItem = nil

    local function readPingMs()
        if not StatsService then return nil end
        if not pingItem then
            local ok, item = pcall(function()
                return StatsService.Network.ServerStatsItem["Data Ping"]
            end)
            if not ok or not item then return nil end
            pingItem = item
        end
        local ok, ms = pcall(pingItem.GetValue, pingItem)
        if not ok then
            pingItem = nil
            return nil
        end
        return ms
    end

    local function adaptiveDistanceForPing(pingMs)
        if pingMs <= 30 then return 15 end
        if pingMs <= 100 then
            return 15 + ((pingMs - 30) / 70) * 5
        end
        if pingMs <= 150 then
            return 20 + ((pingMs - 100) / 50) * 5
        end
        return 25 + (pingMs - 150) * 0.1
    end

    local function adaptiveFpsPenalty(fps)
        if fps >= 55 then return 0, 0 end
        local deficit = math.clamp((55 - fps) / 55, 0, 1)
        return deficit * 12, deficit * 0.10
    end

    local function effectiveParryDistance()
        local base = Config.ParryDistance or 14
        if not Config.AdaptiveRange then return base end
        local distance = adaptiveDistanceForPing(adaptiveMetrics.ping or 80)
        local fpsExtra = adaptiveFpsPenalty(adaptiveMetrics.fps or 60)
        return math.clamp(distance + fpsExtra, 15, ADAPTIVE_MAX_RADIUS)
    end

    local function adaptiveLeadBonus()
        if not Config.AdaptiveRange then return 0 end
        local _, lead = adaptiveFpsPenalty(adaptiveMetrics.fps or 60)
        return lead
    end

    local function adaptiveMetricsStep(now)
        local metrics = adaptiveMetrics
        metrics.frames = metrics.frames + 1
        local elapsed = now - metrics.windowStart
        if elapsed >= 0.25 then
            local measured = metrics.frames / elapsed
            if measured > 0 and measured < 1000 then
                metrics.fps = metrics.fps * 0.4 + measured * 0.6
            end
            metrics.frames = 0
            metrics.windowStart = now
        end

        if now >= metrics.nextPingAt then
            metrics.nextPingAt = now + 0.25
            local ms = readPingMs()
            if type(ms) == "number" and ms == ms and ms >= 0 then
                metrics.rawPing = ms
                metrics.ping = metrics.ping * 0.6 + ms * 0.4
            end
        end

        local label = extraHooks.adaptiveInfoLabel
        local row = extraHooks.adaptiveInfoRow
        if label and row and row.Visible and now >= metrics.infoAt then
            metrics.infoAt = now + 0.2
            label.Text = string.format(
                "PING %dms  FPS %d  R %.1f",
                math.floor((metrics.ping or 80) + 0.5),
                math.floor((metrics.fps or 60) + 0.5),
                extraHooks.effectiveParryDistance()
            )
        end
    end

    extraHooks.effectiveParryDistance = effectiveParryDistance
    extraHooks.adaptiveLeadBonus = adaptiveLeadBonus

    local adaptivePaused = true
    connect(RunService.RenderStepped, function()
        if not running then return end
        if not Config.AdaptiveRange then
            if not adaptivePaused then
                adaptivePaused = true
                adaptiveMetrics.frames = 0
            end
            return
        end
        if adaptivePaused then
            adaptivePaused = false
            adaptiveMetrics.frames = 0
            adaptiveMetrics.windowStart = os.clock()
            adaptiveMetrics.nextPingAt = 0
        end
        adaptiveMetricsStep(os.clock())
    end)
end

--==== Theme ====--
local Theme = {
    bg      = Color3.fromRGB(15, 15, 19),
    header  = Color3.fromRGB(22, 22, 28),
    rail    = Color3.fromRGB(18, 18, 23),
    panel   = Color3.fromRGB(24, 24, 30),
    row     = Color3.fromRGB(31, 31, 39),
    stroke  = Color3.fromRGB(48, 48, 60),
    text    = Color3.fromRGB(236, 236, 243),
    muted   = Color3.fromRGB(136, 136, 152),
    accent  = Color3.fromRGB(96, 168, 255),
    on      = Color3.fromRGB(72, 196, 122),
    off     = Color3.fromRGB(58, 58, 70),
    danger  = Color3.fromRGB(184, 72, 72),
}

--==== UI helpers ====--
local function new(class, props, parent)
    local obj = Instance.new(class)
    for k, v in pairs(props) do
        obj[k] = v
    end
    if parent then
        obj.Parent = parent
    end
    RuntimeLog.NewCount = RuntimeLog.NewCount + 1
    if RuntimeLog.NewCount % 50 == 0 then
        RuntimeLog.Log("INSTANCE", "count=" .. tostring(RuntimeLog.NewCount)
            .. " class=" .. tostring(class)
            .. " parent=" .. (parent and tostring(parent.Name) or "nil")
            .. " stage=" .. tostring(RuntimeLog.Stage))
    end
    return obj
end

local function round(obj, radius)
    return new("UICorner", { CornerRadius = UDim.new(0, radius) }, obj)
end

local function outline(obj, color, thickness)
    return new("UIStroke", {
        Color = color or Theme.stroke,
        Thickness = thickness or 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, obj)
end

local function tween(obj, duration, props, style, direction)
    local info = TweenInfo.new(
        duration or 0.14,
        style or Enum.EasingStyle.Quad,
        direction or Enum.EasingDirection.Out
    )
    local t = TweenService:Create(obj, info, props)
    t:Play()
    return t
end

--==== GUI root ====--
RuntimeLog.Log("UI", "resolving PlayerGui")
local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
if not playerGui then
    playerGui = LocalPlayer:WaitForChild("PlayerGui", 10)
end
RuntimeLog.Log("UI", "PlayerGui ready; clearing old GUIs")

local okHui, hui = pcall(function()
    return gethui and gethui()
end)
local uiParent = (okHui and hui) or playerGui

local function destroyOldGuis(parent)
    if not parent then return end
    for _, child in ipairs(parent:GetChildren()) do
        if child.Name == "AutoParryScratchV2" or child.Name == "AutoParryScratchV2_Loader" then
            pcall(function() child:Destroy() end)
        end
    end
end
destroyOldGuis(uiParent)
if playerGui and playerGui ~= uiParent then
    destroyOldGuis(playerGui)
end
RuntimeLog.Log("UI", "old GUI cleanup done")

--==== Staged Loader UI (prevents frame-1 execution freeze) ====--
local Loader = {}
do
    local LOADER_DELAY = 0.16
    local TOTAL_STAGES = 8
    local currentStage = 0

    local loaderGui = new("ScreenGui", {
        Name = "AutoParryScratchV2_Loader",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = 1000,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, uiParent)

    local card = new("Frame", {
        Name = "LoaderCard",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(248, 94),
        BackgroundColor3 = Theme.bg,
        BorderSizePixel = 0,
    }, loaderGui)
    round(card, 9)
    outline(card, Theme.stroke, 1)

    local topBar = new("Frame", {
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundColor3 = Theme.header,
        BorderSizePixel = 0,
    }, card)
    round(topBar, 9)

    new("Frame", {
        Size = UDim2.new(1, 0, 0, 10),
        Position = UDim2.new(0, 0, 1, -10),
        BackgroundColor3 = Theme.header,
        BorderSizePixel = 0,
    }, topBar)

    local badge = new("Frame", {
        Size = UDim2.fromOffset(3, 11),
        Position = UDim2.fromOffset(8, 7),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
    }, topBar)
    round(badge, 2)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(16, 0),
        Size = UDim2.new(1, -70, 1, 0),
        Font = Enum.Font.GothamBold,
        Text = "CBN  •  Loading Suite",
        TextSize = 10,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, topBar)

    local stageCountLabel = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -54, 0, 0),
        Size = UDim2.fromOffset(46, 24),
        Font = Enum.Font.GothamBold,
        Text = "0 / " .. tostring(TOTAL_STAGES),
        TextSize = 8,
        TextColor3 = Theme.muted,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, topBar)

    local statusLabel = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 34),
        Size = UDim2.new(1, -58, 0, 16),
        Font = Enum.Font.Gotham,
        Text = "Preparing environment...",
        TextSize = 9,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, card)

    local pctLabel = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -46, 0, 34),
        Size = UDim2.fromOffset(34, 16),
        Font = Enum.Font.GothamBold,
        Text = "0%",
        TextSize = 9,
        TextColor3 = Theme.accent,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, card)

    local track = new("Frame", {
        Position = UDim2.fromOffset(12, 58),
        Size = UDim2.new(1, -24, 0, 8),
        BackgroundColor3 = Theme.row,
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, card)
    round(track, 4)
    outline(track, Theme.stroke, 1)

    local fill = new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
    }, track)
    round(fill, 4)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 72),
        Size = UDim2.new(1, -24, 0, 14),
        Font = Enum.Font.Gotham,
        Text = "Staged execution active — preventing frame lock",
        TextSize = 7,
        TextColor3 = Theme.muted,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, card)

    function Loader.Step(pct, message)
        if not running then
            RuntimeLog.Log("STEP", "skipped (not running): " .. tostring(message))
            return
        end
        currentStage = math.min(currentStage + 1, TOTAL_STAGES)
        pct = math.clamp(pct or 0, 0, 100)
        local stepText = tostring(currentStage) .. "/" .. tostring(TOTAL_STAGES)
            .. " " .. tostring(message or "Loading...")
        RuntimeLog.Stage = stepText
        RuntimeLog.Log("STEP", stepText .. " BEGIN instances=" .. tostring(RuntimeLog.NewCount))
        statusLabel.Text = message or "Loading..."
        pctLabel.Text = tostring(math.floor(pct)) .. "%"
        stageCountLabel.Text = tostring(currentStage) .. " / " .. tostring(TOTAL_STAGES)
        pcall(function()
            tween(fill, math.max(0.08, LOADER_DELAY), {
                Size = UDim2.new(pct / 100, 0, 1, 0),
            })
        end)
        if LOADER_DELAY > 0 then
            task.wait(LOADER_DELAY)
        else
            RunService.Heartbeat:Wait()
        end
        RuntimeLog.Log("STEP", stepText .. " END instances=" .. tostring(RuntimeLog.NewCount))
    end

    function Loader.Finish(targetGui)
        if not running then
            RuntimeLog.Log("LOADER", "Finish skipped (not running)")
            pcall(function() loaderGui:Destroy() end)
            return
        end
        RuntimeLog.Stage = "finish"
        RuntimeLog.Log("LOADER", "Finish BEGIN")
        statusLabel.Text = "Ready!"
        pctLabel.Text = "100%"
        stageCountLabel.Text = tostring(TOTAL_STAGES) .. " / " .. tostring(TOTAL_STAGES)
        pcall(function()
            tween(fill, 0.16, { Size = UDim2.new(1, 0, 1, 0) })
        end)
        task.wait(math.max(0.18, LOADER_DELAY))
        RuntimeLog.Log("LOADER", "Finish wait 1 done; showing window")
        if targetGui then
            targetGui.Enabled = true
        end
        pcall(function()
            tween(card, 0.16, { Size = UDim2.fromOffset(230, 84), BackgroundTransparency = 0.2 })
        end)
        task.wait(0.16)
        RuntimeLog.Log("LOADER", "Finish wait 2 done; destroying loader")
        pcall(function() loaderGui:Destroy() end)
        RuntimeLog.Stage = "running"
        RuntimeLog.Log("LOADER", "Finish END")
    end

    function Loader.Destroy()
        pcall(function() loaderGui:Destroy() end)
    end
end
RuntimeLog.Log("UI", "loader UI built")
Loader.Step(10, "Initializing theme & UI root...")

local camera = workspace.CurrentCamera
local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)
local WIN_W = 222
local WIN_H = math.clamp(math.floor(viewport.Y * 0.40), 156, 220)
local HEADER_H = 24
local RAIL_W = 58

local gui = new("ScreenGui", {
    Name = "AutoParryScratchV2",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 999,
    Enabled = false, -- revealed smoothly by Loader.Finish() once all stages settle
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, uiParent)

local win = new("Frame", {
    Name = "Window",
    Size = UDim2.fromOffset(WIN_W, WIN_H),
    Position = UDim2.fromOffset(
        math.clamp(30, 0, math.max(0, viewport.X - WIN_W)),
        math.clamp(46, 0, math.max(0, viewport.Y - WIN_H))
    ),
    BackgroundColor3 = Theme.bg,
    BorderSizePixel = 0,
    ClipsDescendants = true,
}, gui)
round(win, 9)
outline(win, Theme.stroke, 1)

local function clampWindowPosition(x, y)
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
    local maxX = math.max(0, vp.X - win.AbsoluteSize.X)
    local maxY = math.max(0, vp.Y - win.AbsoluteSize.Y)
    return math.clamp(x, 0, maxX), math.clamp(y, 0, maxY)
end

--==== Header (only the grip drags the window) ====--
local header = new("Frame", {
    Name = "Header",
    Size = UDim2.new(1, 0, 0, HEADER_H),
    BackgroundColor3 = Theme.header,
    BorderSizePixel = 0,
}, win)

local accentBar = new("Frame", {
    Size = UDim2.fromOffset(3, 11),
    Position = UDim2.fromOffset(5, 7),
    BackgroundColor3 = Theme.accent,
    BorderSizePixel = 0,
}, header)
round(accentBar, 2)

new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(14, 0),
    Size = UDim2.new(1, -48, 1, 0),
    Font = Enum.Font.GothamBold,
    Text = "CBN",
    TextSize = 10,
    TextColor3 = Theme.text,
    TextXAlignment = Enum.TextXAlignment.Left,
}, header)

local grip = new("TextButton", {
    Name = "DragGrip",
    Size = UDim2.fromOffset(16, 16),
    Position = UDim2.new(1, -21, 0, 5),
    BackgroundColor3 = Theme.row,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Text = "",
}, header)
round(grip, 4)
outline(grip, Theme.stroke, 1)

for row = 0, 2 do
    for col = 0, 1 do
        new("Frame", {
            Size = UDim2.fromOffset(2, 2),
            Position = UDim2.fromOffset(4 + col * 5, 4 + row * 3),
            BackgroundColor3 = Theme.muted,
            BorderSizePixel = 0,
        }, grip)
    end
end

RuntimeLog.Log("UI", "window/header ready")
--==== Tabs + content ====--
local BODY_Y = HEADER_H

local rail = new("ScrollingFrame", {
    Name = "Tabs",
    Position = UDim2.fromOffset(0, BODY_Y),
    Size = UDim2.new(0, RAIL_W, 1, -BODY_Y),
    BackgroundColor3 = Theme.rail,
    BorderSizePixel = 0,
    CanvasSize = UDim2.new(0, 0, 0, 0),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
    ScrollingDirection = Enum.ScrollingDirection.Y,
    ScrollingEnabled = true,
    ScrollBarThickness = 2,
    ScrollBarImageColor3 = Theme.stroke,
    ScrollBarImageTransparency = 0.25,
    ElasticBehavior = Enum.ElasticBehavior.Always,
}, win)
new("UIPadding", {
    PaddingTop = UDim.new(0, 5),
    PaddingBottom = UDim.new(0, 5),
    PaddingLeft = UDim.new(0, 4),
    PaddingRight = UDim.new(0, 4),
}, rail)
new("UIListLayout", {
    Padding = UDim.new(0, 2),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, rail)

new("Frame", {
    Size = UDim2.new(0, 1, 1, -BODY_Y),
    Position = UDim2.fromOffset(RAIL_W, BODY_Y),
    BackgroundColor3 = Theme.stroke,
    BorderSizePixel = 0,
}, win)

local content = new("ScrollingFrame", {
    Name = "Content",
    Position = UDim2.fromOffset(RAIL_W + 1, BODY_Y),
    Size = UDim2.new(1, -RAIL_W - 1, 1, -BODY_Y),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    CanvasSize = UDim2.new(0, 0, 0, 0),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
    ScrollingDirection = Enum.ScrollingDirection.Y,
    ScrollingEnabled = true,
    ScrollBarThickness = 3,
    ScrollBarImageColor3 = Theme.stroke,
    ScrollBarImageTransparency = 0.2,
    ElasticBehavior = Enum.ElasticBehavior.Always,
}, win)
new("UIPadding", {
    PaddingTop = UDim.new(0, 6),
    PaddingBottom = UDim.new(0, 8),
    PaddingLeft = UDim.new(0, 6),
    PaddingRight = UDim.new(0, 7),
}, content)
new("UIListLayout", {
    Padding = UDim.new(0, 5),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, content)

local tabs = {}
local activeTab = nil

-- Forward declaration (defined with the dropdown controls further down).
-- Tabs and modules call this so only one option list can ever be open.
local closeAllDropdowns = function() end

local function addTab(name, order)
    local button = new("TextButton", {
        Name = name,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundColor3 = Theme.rail,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
    }, rail)
    round(button, 5)

    local bar = new("Frame", {
        Size = UDim2.new(0, 2, 0.5, 0),
        Position = UDim2.new(0, 3, 0.25, 0),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
        Visible = false,
    }, button)
    round(bar, 2)

    local label = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(7, 0),
        Size = UDim2.new(1, -6, 1, 0),
        Font = Enum.Font.GothamMedium,
        Text = name,
        TextSize = 9,
        TextColor3 = Theme.muted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = false,
    }, button)

    local page = new("Frame", {
        Name = name .. "Page",
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Visible = false,
    })
    new("UIListLayout", {
        Padding = UDim.new(0, 5),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, page)

    tabs[name] = { Button = button, Label = label, Bar = bar, Page = page }

    connect(button.MouseButton1Click, function()
        if activeTab == name then return end
        activeTab = name
        closeAllDropdowns()
        for tabName, tab in pairs(tabs) do
            local on = tabName == name
            tween(tab.Button, 0.12, {
                BackgroundColor3 = on and Theme.row or Theme.rail,
            })
            tween(tab.Label, 0.12, {
                TextColor3 = on and Theme.text or Theme.muted,
            })
            tab.Bar.Visible = on
            tab.Page.Visible = on
            tab.Page.Parent = on and content or nil
        end
        content.CanvasPosition = Vector2.zero
        local activeEntry = tabs[name]
        if activeEntry and activeEntry.OnShow then
            task.defer(activeEntry.OnShow)
        end
    end)

    return page
end

local combatPage = addTab("Combat", 1)
local playerPage = addTab("Player", 2)
local movementPage = addTab("Movement", 3)
local otherPage = addTab("Other", 4)

activeTab = "Combat"
tabs.Combat.Button.BackgroundColor3 = Theme.row
tabs.Combat.Label.TextColor3 = Theme.text
tabs.Combat.Bar.Visible = true
tabs.Combat.Page.Visible = true
tabs.Combat.Page.Parent = content

RuntimeLog.Log("UI", "tabs/content ready instances=" .. tostring(RuntimeLog.NewCount))
--==== Window drag: grip only ====--
local dragging = false
local dragStart = nil
local dragStartPos = nil

connect(grip.InputBegan, function(input)
    local kind = input.UserInputType
    if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        dragStartPos = win.Position
    end
end)

connect(UserInputService.InputChanged, function(input)
    if not dragging then return end
    local kind = input.UserInputType
    if kind ~= Enum.UserInputType.MouseMovement and kind ~= Enum.UserInputType.Touch then
        return
    end
    local delta = input.Position - dragStart
    local x, y = clampWindowPosition(
        dragStartPos.X.Offset + delta.X,
        dragStartPos.Y.Offset + delta.Y
    )
    win.Position = UDim2.fromOffset(x, y)
end)

connect(UserInputService.InputEnded, function(input)
    local kind = input.UserInputType
    if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
        dragging = false
    end
end)

RuntimeLog.Log("UI", "window drag bound")
--==== CBN launcher (draggable, click to show/hide the window) ====--
local fab = new("TextButton", {
    Name = "CBNLauncher",
    Size = UDim2.fromOffset(40, 40),
    Position = UDim2.fromOffset(math.max(8, viewport.X - 52), 16),
    BackgroundColor3 = Theme.header,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Text = "CBN",
    Font = Enum.Font.GothamBold,
    TextSize = 10,
    TextColor3 = Theme.accent,
    TextXAlignment = Enum.TextXAlignment.Center,
    TextYAlignment = Enum.TextYAlignment.Center,
}, gui)
round(fab, 20)
outline(fab, Theme.accent, 1)

local fabDragging = false
local fabStart = nil
local fabStartPos = nil
local fabMoved = false

connect(fab.InputBegan, function(input)
    local kind = input.UserInputType
    if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
        fabDragging = true
        fabMoved = false
        fabStart = input.Position
        fabStartPos = fab.Position
    end
end)

connect(UserInputService.InputChanged, function(input)
    if not fabDragging then return end
    local kind = input.UserInputType
    if kind ~= Enum.UserInputType.MouseMovement and kind ~= Enum.UserInputType.Touch then
        return
    end
    local delta = input.Position - fabStart
    if math.abs(delta.X) + math.abs(delta.Y) > 5 then
        fabMoved = true
    end
    local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or viewport
    local x = math.clamp(fabStartPos.X.Offset + delta.X, 0, math.max(0, vp.X - fab.AbsoluteSize.X))
    local y = math.clamp(fabStartPos.Y.Offset + delta.Y, 0, math.max(0, vp.Y - fab.AbsoluteSize.Y))
    fab.Position = UDim2.fromOffset(x, y)
end)

connect(UserInputService.InputEnded, function(input)
    if not fabDragging then return end
    local kind = input.UserInputType
    if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
        fabDragging = false
        if not fabMoved then
            win.Visible = not win.Visible
        end
    end
end)

Loader.Step(24, "Building window & navigation tabs...")

--==== Compact controls ====--
local function makePill(parent, initial, onChanged, width)
    width = width or 32
    local pill = new("TextButton", {
        Size = UDim2.fromOffset(width, 15),
        Position = UDim2.new(1, -(width + 5), 0.5, -7.5),
        BackgroundColor3 = initial and Theme.on or Theme.off,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = initial and "ON" or "OFF",
        Font = Enum.Font.GothamBold,
        TextSize = 8,
        TextColor3 = Theme.text,
        ZIndex = 3,
    }, parent)
    round(pill, 8)

    local state = initial and true or false
    local function set(value)
        state = value and true or false
        pill.Text = state and "ON" or "OFF"
        pill.BackgroundColor3 = state and Theme.on or Theme.off
    end

    connect(pill.MouseButton1Click, function()
        local owner = pill.Parent
        local context = tostring(owner and owner.Name or "?")
        if owner and owner.Parent and owner.Parent.Name ~= "Inner" then
            context = tostring(owner.Parent.Name) .. "/" .. context
        end
        RuntimeLog.Log("CLICK", "pill " .. context .. " -> " .. (state and "OFF" or "ON"))
        set(not state)
        if onChanged then onChanged(state) end
    end)

    set(state)
    return pill, set
end

local function makeModule(parent, order, title, options)
    options = options or {}
    RuntimeLog.Log("MODULE", "build BEGIN " .. tostring(title))
    local hasToggle = options.toggleKey ~= nil
    local card = new("Frame", {
        Name = title,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.panel,
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, parent)
    round(card, 7)
    outline(card, Theme.stroke, 1)
    new("UIListLayout", {
        Padding = UDim.new(0, 0),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, card)

    local moduleHeader = new("Frame", {
        Name = "Header",
        LayoutOrder = 1,
        Size = UDim2.new(1, 0, 0, 25),
        BackgroundColor3 = Theme.header,
        BorderSizePixel = 0,
    }, card)

    local openButton = new("TextButton", {
        Name = "Open",
        Size = UDim2.new(1, hasToggle and -40 or 0, 1, 0),
        BackgroundTransparency = 1,
        AutoButtonColor = false,
        Text = "",
    }, moduleHeader)

    local arrow = new("TextLabel", {
        Name = "Arrow",
        Size = UDim2.fromOffset(12, 12),
        Position = UDim2.fromOffset(8, 6),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = ">",
        TextSize = 11,
        TextColor3 = Theme.muted,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        Rotation = 0,
    }, openButton)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(23, 0),
        Size = UDim2.new(1, -26, 1, 0),
        Font = Enum.Font.GothamMedium,
        Text = title,
        TextSize = 9,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, openButton)

    new("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = Theme.stroke,
        BackgroundTransparency = 0.45,
        BorderSizePixel = 0,
    }, moduleHeader)

    local pillObj, setPill = nil, nil
    if hasToggle then
        pillObj, setPill = makePill(moduleHeader, Config[options.toggleKey], function(on)
            Config[options.toggleKey] = on
            if options.onToggle then options.onToggle(on) end
        end)
    end

    local panel = new("Frame", {
        Name = "Settings",
        LayoutOrder = 2,
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
    }, card)

    local inner = new("Frame", {
        Name = "Inner",
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
    }, panel)
    new("UIPadding", {
        PaddingTop = UDim.new(0, 4),
        PaddingBottom = UDim.new(0, 5),
        PaddingLeft = UDim.new(0, 5),
        PaddingRight = UDim.new(0, 5),
    }, inner)
    new("UIListLayout", {
        Padding = UDim.new(0, 4),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, inner)

    local module = {
        Card = card,
        Header = moduleHeader,
        Inner = inner,
        Panel = panel,
        Open = false,
        ResizeTries = 0,
        Tween = nil,
        onOpen = options.onOpen,
    }
    if pillObj then
        module.Pill = pillObj
    end
    module.SetPill = setPill

    -- While the module is open, keep the settings panel exactly as tall as its
    -- content. Rows that expand in place (e.g. dropdown option lists) would
    -- otherwise be clipped by the panel/card while the module height stayed put.
    connect(inner:GetPropertyChangedSignal("AbsoluteSize"), function()
        if not module.Open then return end
        local height = inner.AbsoluteSize.Y
        if height <= 0 then return end
        if module.Tween then
            module.Tween:Cancel()
            module.Tween = nil
        end
        module.Panel.Size = UDim2.new(1, 0, 0, height)
    end)

    function module:resize()
        if not self.Open then return end
        local height = inner.AbsoluteSize.Y
        if height <= 0 then
            -- AbsoluteSize is only valid after a render step, so retry there
            -- instead of task.defer (which can resolve before layout is done).
            if self.ResizeTries >= 10 then return end
            self.ResizeTries = self.ResizeTries + 1
            RunService.RenderStepped:Once(function()
                if self.Open then self:resize() end
            end)
            return
        end
        self.ResizeTries = 0
        if self.Tween then self.Tween:Cancel() end
        self.Tween = tween(self.Panel, 0.16, {
            Size = UDim2.new(1, 0, 0, height),
        }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    end

    function module:setOpen(open)
        if self.Open == open then return end
        RuntimeLog.Log("CLICK", "module " .. tostring(self.Card and self.Card.Name)
            .. " open=" .. tostring(open))
        self.Open = open
        closeAllDropdowns()
        tween(arrow, 0.16, { Rotation = open and 90 or 0 })
        if open then
            self.ResizeTries = 0
            if self.onOpen then self.onOpen() end
            task.defer(function()
                if self.Open then self:resize() end
            end)
        else
            if self.Tween then self.Tween:Cancel() end
            self.Tween = tween(self.Panel, 0.14, {
                Size = UDim2.new(1, 0, 0, 0),
            }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        end
    end

    connect(openButton.MouseButton1Click, function()
        module:setOpen(not module.Open)
    end)

    if options.defaultOpen then
        task.defer(function() module:setOpen(true) end)
    end

    RuntimeLog.Log("MODULE", "build END " .. tostring(title))
    return module
end

local function makeSimpleToggle(parent, order, title, key, onToggle)
    RuntimeLog.Log("MODULE", "simple BEGIN " .. tostring(title))
    local card = new("Frame", {
        Name = title,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 25),
        BackgroundColor3 = Theme.panel,
        BorderSizePixel = 0,
    }, parent)
    round(card, 7)
    outline(card, Theme.stroke, 1)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.new(1, -48, 1, 0),
        Font = Enum.Font.GothamMedium,
        Text = title,
        TextSize = 9,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, card)

    makePill(card, Config[key], function(on)
        Config[key] = on
        if onToggle then onToggle(on) end
    end)
    RuntimeLog.Log("MODULE", "simple END " .. tostring(title))
    return card
end

local function makeToggleRow(parent, order, label, get, set, onChanged)
    local row = new("Frame", {
        Name = label,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 23),
        BackgroundColor3 = Theme.row,
        BorderSizePixel = 0,
    }, parent)
    round(row, 5)

    local hit = new("TextButton", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        AutoButtonColor = false,
        Text = "",
        ZIndex = 1,
    }, row)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(7, 0),
        Size = UDim2.new(1, -44, 1, 0),
        Font = Enum.Font.Gotham,
        Text = label,
        TextSize = 9,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 2,
    }, row)

    local pill, setPill = makePill(row, get(), function(on)
        set(on)
        if onChanged then onChanged(on) end
    end)
    pill.ZIndex = 3

    connect(hit.MouseButton1Click, function()
        local on = not get()
        RuntimeLog.Log("CLICK", "row " .. tostring(label) .. " -> " .. (on and "ON" or "OFF"))
        set(on)
        setPill(on)
        if onChanged then onChanged(on) end
    end)

    return row, setPill
end

local function makeActionRow(parent, order, label, buttonText, onPress)
    local row = new("Frame", {
        Name = label,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 23),
        BackgroundColor3 = Theme.row,
        BorderSizePixel = 0,
    }, parent)
    round(row, 5)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(7, 0),
        Size = UDim2.new(1, -82, 1, 0),
        Font = Enum.Font.Gotham,
        Text = label,
        TextSize = 9,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)

    local button = new("TextButton", {
        Size = UDim2.fromOffset(70, 16),
        Position = UDim2.new(1, -75, 0.5, -8),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = buttonText,
        Font = Enum.Font.GothamBold,
        TextSize = 8,
        TextColor3 = Theme.bg,
    }, row)
    round(button, 4)
    connect(button.MouseButton1Click, function()
        RuntimeLog.Log("CLICK", "action " .. tostring(label) .. " [" .. tostring(buttonText) .. "]")
        if onPress then onPress() end
    end)
    return row
end

local function makeStepperRow(parent, order, label, getText, onStep)
    local row = new("Frame", {
        Name = label,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 23),
        BackgroundColor3 = Theme.row,
        BorderSizePixel = 0,
    }, parent)
    round(row, 5)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(7, 0),
        Size = UDim2.new(1, -94, 1, 0),
        Font = Enum.Font.Gotham,
        Text = label,
        TextSize = 9,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)

    local minus = new("TextButton", {
        Size = UDim2.fromOffset(18, 16),
        Position = UDim2.new(1, -88, 0.5, -8),
        BackgroundColor3 = Theme.off,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "-",
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextColor3 = Theme.text,
    }, row)
    round(minus, 4)

    local value = new("TextLabel", {
        BackgroundColor3 = Theme.off,
        Size = UDim2.fromOffset(46, 16),
        Position = UDim2.new(1, -68, 0.5, -8),
        Font = Enum.Font.GothamBold,
        Text = getText(),
        TextSize = 8,
        TextColor3 = Theme.accent,
        TextXAlignment = Enum.TextXAlignment.Center,
    }, row)
    round(value, 4)

    local plus = new("TextButton", {
        Size = UDim2.fromOffset(18, 16),
        Position = UDim2.new(1, -20, 0.5, -8),
        BackgroundColor3 = Theme.off,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "+",
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextColor3 = Theme.text,
    }, row)
    round(plus, 4)

    local function refresh()
        value.Text = getText()
    end

    local function attach(button, direction)
        local holding = false
        connect(button.InputBegan, function(input)
            local kind = input.UserInputType
            if kind ~= Enum.UserInputType.MouseButton1 and kind ~= Enum.UserInputType.Touch then return end
            holding = true
            onStep(direction)
            refresh()
            task.spawn(function()
                task.wait(0.38)
                local expires = os.clock() + 30
                while holding and running and button.Visible and os.clock() < expires do
                    onStep(direction)
                    refresh()
                    task.wait(0.06)
                end
                holding = false
            end)
        end)
        connect(button.InputEnded, function(input)
            local kind = input.UserInputType
            if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
                holding = false
            end
        end)
    end
    attach(minus, -1)
    attach(plus, 1)

    return row, refresh
end

local function makeNumberInputRow(parent, order, label, get, set, onChanged, opts)
    opts = opts or {}
    local wrapped = opts.wrapLabel == true
    local rowHeight = opts.height or (wrapped and 38 or 23)
    local labelSize = opts.labelSize or (wrapped and 8 or 9)
    local boxWidth = opts.boxWidth or 64
    local minValue = opts.minValue or 0
    local maxValue = opts.maxValue or 999
    local row = new("Frame", {
        Name = opts.name or label,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, rowHeight),
        BackgroundColor3 = Theme.row,
        BorderSizePixel = 0,
    }, parent)
    round(row, 5)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(7, wrapped and 2 or 0),
        Size = wrapped and UDim2.new(1, -(boxWidth + 16), 0, rowHeight - 4)
            or UDim2.new(1, -(boxWidth + 16), 1, 0),
        Font = Enum.Font.Gotham,
        Text = label,
        TextSize = labelSize,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = wrapped and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
        TextWrapped = wrapped,
    }, row)

    local box = new("TextBox", {
        Size = UDim2.fromOffset(boxWidth, 16),
        Position = UDim2.new(1, -(boxWidth + 5), 0.5, -8),
        BackgroundColor3 = Theme.off,
        BorderSizePixel = 0,
        Text = tostring(get() or 0),
        PlaceholderText = "0",
        PlaceholderColor3 = Theme.muted,
        ClearTextOnFocus = false,
        Font = Enum.Font.GothamBold,
        TextSize = 8,
        TextColor3 = Theme.accent,
        TextXAlignment = Enum.TextXAlignment.Center,
    }, row)
    round(box, 4)
    local boxStroke = outline(box, Theme.stroke, 1)
    boxStroke.Transparency = 0.45

    local function commit()
        local n = tonumber(box.Text)
        if not n or n ~= n then n = get() or 0 end
        n = math.clamp(math.floor(n), minValue, maxValue)
        set(n)
        box.Text = tostring(n)
        if onChanged then onChanged(n) end
    end

    connect(box.FocusLost, function()
        commit()
    end)

    return row
end

--==== Animated dropdown row ====--
-- A compact select: the trigger shows the current value with a chevron and the
-- option list opens in-flow underneath. Both the list and the row tween their
-- height with the same easing, so the card grows smoothly and the rows below
-- glide down instead of overlapping or jumping. Colours come straight from
-- Theme, so the control sits naturally beside every other row.
local dropdownClosers = {}

closeAllDropdowns = function()
    local closers = {}
    for owner, closer in pairs(dropdownClosers) do
        dropdownClosers[owner] = nil
        closers[#closers + 1] = closer
    end
    for _, closer in ipairs(closers) do
        pcall(closer)
    end
end

local function makeDropdownRow(parent, order, label, options, getValue, setValue, opts)
    opts = opts or {}
    local itemHeight = opts.itemHeight or 24
    local triggerWidth = opts.triggerWidth or 64
    local contentHeight = 4 + #options * itemHeight
    local rowHeight = opts.rowHeight or 23
    local wrapLabel = opts.wrapLabel == true
    local gap = 3

    local wrapper = new("Frame", {
        Name = label,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, rowHeight),
        BackgroundTransparency = 1,
    }, parent)

    local row = new("Frame", {
        Name = "Row",
        Size = UDim2.new(1, 0, 0, rowHeight),
        BackgroundColor3 = Theme.row,
        BorderSizePixel = 0,
    }, wrapper)
    round(row, 5)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(7, wrapLabel and 2 or 0),
        Size = wrapLabel and UDim2.new(1, -(triggerWidth + 12), 0, rowHeight - 4)
            or UDim2.new(1, -(triggerWidth + 12), 1, 0),
        Font = Enum.Font.Gotham,
        Text = label,
        TextSize = wrapLabel and (opts.labelSize or 8) or 9,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = wrapLabel and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
        TextWrapped = wrapLabel,
    }, row)

    local trigger = new("TextButton", {
        Name = "Trigger",
        Size = UDim2.fromOffset(triggerWidth, 16),
        Position = UDim2.new(1, -(triggerWidth + 5), 0.5, -8),
        BackgroundColor3 = Theme.off,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
        ZIndex = 2,
    }, row)
    round(trigger, 4)
    local triggerStroke = outline(trigger, Theme.stroke, 1)
    triggerStroke.Transparency = 0.45

    local valueText = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(6, 0),
        Size = UDim2.new(1, -19, 1, 0),
        Font = Enum.Font.GothamBold,
        Text = "",
        TextSize = 8,
        TextColor3 = Theme.accent,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 3,
    }, trigger)

    -- ">" rotated 90 degrees points down; tweening Rotation makes open/close
    -- read as one fluid motion instead of swapping glyphs.
    local chevron = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.fromOffset(10, 10),
        Position = UDim2.new(1, -13, 0.5, -5),
        Font = Enum.Font.GothamBold,
        Text = ">",
        TextSize = 9,
        TextColor3 = Theme.muted,
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        Rotation = 0,
        ZIndex = 3,
    }, trigger)

    local panel = new("Frame", {
        Name = "Options",
        Position = UDim2.fromOffset(0, rowHeight),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Visible = false,
    }, wrapper)

    local sheet = new("Frame", {
        Name = "Sheet",
        Position = UDim2.fromOffset(0, gap),
        Size = UDim2.new(1, 0, 0, contentHeight),
        BackgroundColor3 = Theme.header,
        BorderSizePixel = 0,
    }, panel)
    round(sheet, 5)
    outline(sheet, Theme.stroke, 1)

    local buttons = {}

    local function currentOption()
        local value = getValue()
        for _, option in ipairs(options) do
            if option.value == value then
                return option
            end
        end
        return nil
    end

    local function stopHover(entry)
        if entry.ButtonTween then
            entry.ButtonTween:Cancel()
            entry.ButtonTween = nil
        end
        if entry.LabelTween then
            entry.LabelTween:Cancel()
            entry.LabelTween = nil
        end
    end

    local function refresh()
        local option = currentOption()
        if opts.format then
            valueText.Text = opts.format(getValue(), option)
        else
            valueText.Text = option and option.label or ""
        end
        for _, entry in ipairs(buttons) do
            stopHover(entry)
            local on = option ~= nil and entry.Option.value == option.value
            entry.Selected = on
            entry.Bar.Visible = on
            entry.Label.TextColor3 = on and Theme.accent or Theme.text
            entry.Button.BackgroundColor3 = on and Theme.accent or Theme.row
            entry.Button.BackgroundTransparency = on and 0.8 or 0.35
        end
    end

    local open = false
    local seq = 0
    local panelTween = nil
    local wrapperTween = nil

    local function animate(openNow)
        seq = seq + 1
        local mine = seq
        if panelTween then panelTween:Cancel() end
        if wrapperTween then wrapperTween:Cancel() end
        panel.Visible = true
        local panelHeight = openNow and (gap + contentHeight) or 0
        local wrapperHeight = openNow and (rowHeight + gap + contentHeight) or rowHeight
        panelTween = tween(panel, 0.22, {
            Size = UDim2.new(1, 0, 0, panelHeight),
        }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
        wrapperTween = tween(wrapper, 0.22, {
            Size = UDim2.new(1, 0, 0, wrapperHeight),
        }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
        if not openNow then
            panelTween.Completed:Connect(function(state)
                if state == Enum.PlaybackState.Completed and mine == seq and not open then
                    panel.Visible = false
                end
            end)
        end
        tween(trigger, 0.18, { BackgroundColor3 = openNow and Theme.row or Theme.off })
        tween(triggerStroke, 0.18, {
            Color = openNow and Theme.accent or Theme.stroke,
            Transparency = openNow and 0.1 or 0.45,
        })
        tween(chevron, 0.2, {
            Rotation = openNow and 90 or 0,
            TextColor3 = openNow and Theme.accent or Theme.muted,
        }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
    end

    local function setOpen(nextOpen)
        nextOpen = nextOpen and true or false
        if open == nextOpen then return end
        if nextOpen then
            closeAllDropdowns() -- only one option list may be open at a time
            open = true
            dropdownClosers[wrapper] = function() setOpen(false) end
        else
            open = false
            dropdownClosers[wrapper] = nil
        end
        refresh()
        animate(nextOpen)
    end

    for index, option in ipairs(options) do
        local button = new("TextButton", {
            Name = tostring(option.value),
            Size = UDim2.new(1, -8, 0, itemHeight - 2),
            Position = UDim2.fromOffset(4, 2 + (index - 1) * itemHeight),
            BackgroundColor3 = Theme.row,
            BackgroundTransparency = 0.35,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = "",
            ZIndex = 2,
        }, sheet)
        round(button, 4)

        local bar = new("Frame", {
            Size = UDim2.new(0, 2, 1, -10),
            Position = UDim2.fromOffset(3, 5),
            BackgroundColor3 = Theme.accent,
            BorderSizePixel = 0,
            Visible = false,
            ZIndex = 3,
        }, button)
        round(bar, 1)

        local title = new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(9, option.hint and 3 or 0),
            Size = option.hint and UDim2.new(1, -16, 0, 11) or UDim2.new(1, -16, 1, 0),
            Font = Enum.Font.GothamMedium,
            Text = option.label,
            TextSize = 8,
            TextColor3 = Theme.text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 3,
        }, button)

        local hint = nil
        if option.hint then
            hint = new("TextLabel", {
                BackgroundTransparency = 1,
                Position = UDim2.fromOffset(9, 14),
                Size = UDim2.new(1, -16, 0, 10),
                Font = Enum.Font.Gotham,
                Text = option.hint,
                TextSize = 7,
                TextColor3 = Theme.muted,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 3,
            }, button)
        end

        local entry = {
            Button = button,
            Label = title,
            Hint = hint,
            Bar = bar,
            Option = option,
            Selected = false,
            ButtonTween = nil,
            LabelTween = nil,
        }
        buttons[#buttons + 1] = entry

        connect(button.MouseEnter, function()
            if not open then return end
            if entry.ButtonTween then entry.ButtonTween:Cancel() end
            if entry.LabelTween then entry.LabelTween:Cancel() end
            entry.ButtonTween = tween(button, 0.12, {
                BackgroundColor3 = entry.Selected and Theme.accent or Theme.off,
                BackgroundTransparency = entry.Selected and 0.78 or 0.05,
            })
            entry.LabelTween = tween(title, 0.12, {
                TextColor3 = entry.Selected and Theme.accent or Theme.text,
            })
        end)

        connect(button.MouseLeave, function()
            if entry.ButtonTween then entry.ButtonTween:Cancel() end
            if entry.LabelTween then entry.LabelTween:Cancel() end
            entry.ButtonTween = tween(button, 0.16, {
                BackgroundColor3 = entry.Selected and Theme.accent or Theme.row,
                BackgroundTransparency = entry.Selected and 0.8 or 0.35,
            })
            entry.LabelTween = tween(title, 0.16, {
                TextColor3 = entry.Selected and Theme.accent or Theme.text,
            })
        end)

        connect(button.MouseButton1Click, function()
            if not open then return end
            RuntimeLog.Log("CLICK", "dropdown " .. tostring(label) .. " = "
                .. tostring(option.label or option.value))
            setValue(option.value)
            refresh()
            setOpen(false)
        end)
    end

    connect(trigger.MouseEnter, function()
        if open then return end
        tween(trigger, 0.16, { BackgroundColor3 = Theme.row })
        tween(triggerStroke, 0.16, { Transparency = 0.22 })
    end)

    connect(trigger.MouseLeave, function()
        if open then return end
        tween(trigger, 0.16, { BackgroundColor3 = Theme.off })
        tween(triggerStroke, 0.16, { Transparency = 0.45 })
    end)

    connect(trigger.MouseButton1Click, function()
        RuntimeLog.Log("CLICK", "dropdown " .. tostring(label) .. " open=" .. tostring(not open))
        setOpen(not open)
    end)

    refresh()
    return wrapper, refresh, setOpen
end

local function makeSliderRow(parent, order, opts)
    opts = opts or {}
    local minValue = opts.min or SLIDER_MIN
    local maxValue = opts.max or SLIDER_MAX
    local getValue = opts.getValue or function() return Config.ParryDistance end
    local setValue = opts.setValue or function(value) Config.ParryDistance = value end
    local wrapped = opts.wrapLabel == true
    local rowHeight = opts.height or (wrapped and 52 or 38)
    local valueWidth = wrapped and 42 or 92
    local row = new("Frame", {
        Name = opts.name or "ParryDistance",
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, rowHeight),
        BackgroundColor3 = Theme.row,
        BorderSizePixel = 0,
    }, parent)
    round(row, 5)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(7, 2),
        Size = wrapped and UDim2.new(1, -(valueWidth + 16), 0, rowHeight - 24)
            or UDim2.new(1, -92, 0, 14),
        Font = Enum.Font.Gotham,
        Text = opts.label or "Parry Distance",
        TextSize = wrapped and 8 or 9,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = wrapped and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
        TextWrapped = wrapped,
    }, row)

    local valueLabel = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -valueWidth, 0, 2),
        Size = UDim2.fromOffset(wrapped and valueWidth - 6 or 86, 14),
        Font = Enum.Font.GothamBold,
        Text = "",
        TextSize = 8,
        TextColor3 = Theme.accent,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, row)

    local trackHit = new("TextButton", {
        Position = UDim2.fromOffset(7, wrapped and (rowHeight - 19) or 17),
        Size = UDim2.new(1, -14, 0, 18),
        BackgroundTransparency = 1,
        AutoButtonColor = false,
        Text = "",
    }, row)

    local track = new("Frame", {
        Position = UDim2.new(0, 0, 0.5, -1.5),
        Size = UDim2.new(1, 0, 0, 3),
        BackgroundColor3 = Theme.off,
        BorderSizePixel = 0,
    }, trackHit)
    round(track, 2)

    local fill = new("Frame", {
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Theme.accent,
        BorderSizePixel = 0,
    }, track)
    round(fill, 2)

    local knob = new("Frame", {
        Size = UDim2.fromOffset(10, 10),
        Position = UDim2.new(0, 0, 0.5, -5),
        BackgroundColor3 = Theme.text,
        BorderSizePixel = 0,
        ZIndex = 2,
    }, trackHit)
    round(knob, 5)
    outline(knob, Theme.bg, 2)

    local function refresh()
        if not gui.Parent then return end
        local span = math.max(1, maxValue - minValue)
        local current = math.clamp(getValue(), minValue, maxValue)
        local t = math.clamp((current - minValue) / span, 0, 1)
        fill.Size = UDim2.new(t, 0, 1, 0)
        local width = track.AbsoluteSize.X
        knob.Position = UDim2.new(0, t * width - 5, 0.5, -5)
        if opts.formatValue then
            valueLabel.Text = opts.formatValue(current)
        else
            valueLabel.Text = tostring(current) .. " studs"
        end
    end

    refresh()
    connect(track:GetPropertyChangedSignal("AbsoluteSize"), refresh)
    task.defer(refresh)
    task.delay(0.1, refresh)

    local sliderDragging = false
    local function setFromX(x)
        local width = track.AbsoluteSize.X
        if width <= 0 then return end
        local t = math.clamp((x - track.AbsolutePosition.X) / width, 0, 1)
        local value = math.floor(minValue + t * (maxValue - minValue) + 0.5)
        setValue(math.clamp(value, minValue, maxValue))
        refresh()
    end

    connect(trackHit.InputBegan, function(input)
        local kind = input.UserInputType
        if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
            sliderDragging = true
            content.ScrollingEnabled = false
            RuntimeLog.Log("CLICK", "slider " .. tostring(opts.label or "Parry Distance")
                .. " drag BEGIN value=" .. tostring(getValue()))
            setFromX(input.Position.X)
        end
    end)

    connect(UserInputService.InputChanged, function(input)
        if not sliderDragging then return end
        local kind = input.UserInputType
        if kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch then
            setFromX(input.Position.X)
        end
    end)

    connect(UserInputService.InputEnded, function(input)
        if not sliderDragging then return end
        local kind = input.UserInputType
        if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
            RuntimeLog.Log("CLICK", "slider " .. tostring(opts.label or "Parry Distance")
                .. " drag END value=" .. tostring(getValue()))
            sliderDragging = false
            content.ScrollingEnabled = true
        end
    end)

    return row, refresh
end

Loader.Step(38, "Loading Combat & Auto Parry UI...")

--==== Combat ====--
do
local autoParryModule = makeModule(combatPage, 1, "Auto Parry", {
    toggleKey = "AutoParry",
    onToggle = function(on)
        if not on and resetParryState then resetParryState() end
    end,
})

local parryDistanceRow = makeSliderRow(autoParryModule.Inner, 1)

local function syncAdaptiveRows()
    if parryDistanceRow then
        parryDistanceRow.Visible = not Config.AdaptiveRange
    end
    if extraHooks.adaptiveInfoRow then
        extraHooks.adaptiveInfoRow.Visible = Config.AdaptiveRange
        task.defer(function() autoParryModule:resize() end)
    end
end

makeToggleRow(autoParryModule.Inner, 3, "Adaptive Range", function()
    return Config.AdaptiveRange
end, function(on)
    Config.AdaptiveRange = on
end, function(on)
    syncAdaptiveRows()
end)

extraHooks.adaptiveInfoRow = new("Frame", {
    Name = "AdaptiveInfo",
    LayoutOrder = 4,
    Size = UDim2.new(1, 0, 0, 20),
    BackgroundColor3 = Theme.row,
    BorderSizePixel = 0,
    Visible = Config.AdaptiveRange,
}, autoParryModule.Inner)
round(extraHooks.adaptiveInfoRow, 5)
extraHooks.adaptiveInfoLabel = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(7, 0),
    Size = UDim2.new(1, -14, 1, 0),
    Font = Enum.Font.GothamMedium,
    Text = "PING --ms  FPS --  R --",
    TextSize = 8,
    TextColor3 = Theme.accent,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, extraHooks.adaptiveInfoRow)
syncAdaptiveRows()

makeToggleRow(autoParryModule.Inner, 5, "Blatant", function()
    return Config.Blatant
end, function(on)
    Config.Blatant = on
end, function(on)
    if not on and blatantReset then blatantReset() end
end)

local curveModeRow
local function syncCurveMode()
    if curveModeRow then
        curveModeRow.Visible = Config.AutoCurve
        task.defer(function() autoParryModule:resize() end)
    end
end

makeToggleRow(autoParryModule.Inner, 6, "Auto Curve", function()
    return Config.AutoCurve
end, function(on)
    Config.AutoCurve = on
end, function(on)
    if on and autoCurveEnable then autoCurveEnable() end
    syncCurveMode()
end)

curveModeRow = makeDropdownRow(autoParryModule.Inner, 7, "Curve Aim", {
    { value = "random", label = "RANDOM" },
    { value = "nearest", label = "NEAREST" },
    { value = "farthest", label = "FARTHEST" },
    { value = "randomplayer", label = "RANDOM PLAYER" },
    { value = "up", label = "UP" },
}, function()
    return Config.AutoCurveMode
end, function(value)
    Config.AutoCurveMode = value
end, {
    triggerWidth = 64,
    itemHeight = 21,
    format = function(value)
        if value == "randomplayer" then return "PLAYER" end
        return string.upper(tostring(value or ""))
    end,
})
curveModeRow.Visible = Config.AutoCurve

local abilityGuardRow = nil
local clashBreakerRow = nil
local autoAbilityRow = nil
local setAbilityGuardPill = nil
local setClashBreakerPill = nil
local setAutoAbilityPill = nil
local function syncSmartRows()
    local visible = not Config.SmartParry
    if abilityGuardRow then abilityGuardRow.Visible = visible end
    if clashBreakerRow then clashBreakerRow.Visible = visible end
    if autoAbilityRow then autoAbilityRow.Visible = visible end
    task.defer(function() autoParryModule:resize() end)
end

makeToggleRow(autoParryModule.Inner, 8, "SmartParry", function()
    return Config.SmartParry
end, function(on)
    Config.SmartParry = on
end, function(on)
    if on then
        -- SmartParry hardcodes all three helpers; keep the manual rows at
        -- their default OFF state for whenever SmartParry is switched off.
        Config.AbilityGuard = false
        Config.ClashBreaker = false
        Config.AutoAbility = false
        if setAbilityGuardPill then setAbilityGuardPill(false) end
        if setClashBreakerPill then setClashBreakerPill(false) end
        if setAutoAbilityPill then setAutoAbilityPill(false) end
    end
    syncSmartRows()
end)

abilityGuardRow, setAbilityGuardPill = makeToggleRow(autoParryModule.Inner, 9, "Ability Guard", function()
    return Config.AbilityGuard
end, function(on)
    Config.AbilityGuard = on
end)

clashBreakerRow, setClashBreakerPill = makeToggleRow(autoParryModule.Inner, 10, "Clash Breaker", function()
    return Config.ClashBreaker
end, function(on)
    Config.ClashBreaker = on
end)

autoAbilityRow, setAutoAbilityPill = makeToggleRow(autoParryModule.Inner, 11, "Auto Ability", function()
    return Config.AutoAbility
end, function(on)
    Config.AutoAbility = on
end)

syncSmartRows()

makeToggleRow(autoParryModule.Inner, 12, "Parry Ring", function()
    return Config.ParryRangeRing
end, function(on)
    Config.ParryRangeRing = on
    if not on and extraHooks.parryRingReset then extraHooks.parryRingReset() end
end)

end

Loader.Step(52, "Loading Player & Phase UI...")

--==== Player ====--
local autoReadyModule = makeModule(playerPage, 1, "Auto Ready", {
    toggleKey = "AutoReady",
    onToggle = function(on)
        if on and autoReadyRefresh then autoReadyRefresh() end
    end,
})
makeActionRow(autoReadyModule.Inner, 1, "Ready Spot", "SET HERE", function()
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if root then
        Config.ReadyPosition = root.Position
        if autoReadyRefresh then autoReadyRefresh() end
    end
end)

makeSimpleToggle(playerPage, 2, "Freeze", "Freeze", function(on)
    if not on and freezeReset then freezeReset() end
end)

do
    -- Phase (formerly Noclip), engine ported from dbTools. The Mode dropdown
    -- picks what Phase crosses: Walls (vertical parts only), Ground (flat
    -- parts only) or Both (everything).
    local phaseModule = makeModule(playerPage, 3, "Phase", {
        toggleKey = "Noclip",
        onToggle = function(on)
            if not on and noclipReset then noclipReset() end
        end,
    })
    phaseModule.Card.Name = "Phase"
    makeDropdownRow(phaseModule.Inner, 1, "Mode", {
        { value = "walls", label = "WALLS", short = "WALLS" },
        { value = "ground", label = "GROUND", short = "GROUND" },
        { value = "both", label = "BOTH", short = "BOTH" },
    }, function()
        return Config.PhaseMode
    end, function(value)
        Config.PhaseMode = value
    end, {
        triggerWidth = 64,
        itemHeight = 22,
        format = function(_, option)
            return option and option.short or "WALLS"
        end,
    })
end

do
    -- AutoRejoin: turning it on forces an immediate rejoin / server change.
    -- While it stays on, it also rejoins after a kick or disconnect. The Mode
    -- dropdown picks the same server (Exact) or a new server in your closest
    -- region with more than 6 players (New).
    local rejoinModule = makeModule(playerPage, 4, "AutoRejoin", {
        toggleKey = "AutoRejoin",
        onToggle = function(on)
            if on and autoRejoinForce then autoRejoinForce() end
        end,
    })
    makeDropdownRow(rejoinModule.Inner, 1, "Mode", {
        { value = "exact", label = "EXACT SERVER", short = "EXACT" },
        { value = "new", label = "NEW SERVER", short = "NEW" },
    }, function()
        return Config.AutoRejoinMode
    end, function(value)
        Config.AutoRejoinMode = value
    end, {
        triggerWidth = 64,
        itemHeight = 22,
        format = function(_, option)
            return option and option.short or "EXACT"
        end,
    })

    -- Activate after duration: when ON, AutoRejoin starts a countdown as soon
    -- as AutoRejoin is enabled. When the countdown ends, the selected mode
    -- (Exact or New server) runs. All three fields default to 0.
    local delayRows = {}
    local minPlayerRow = nil
    local minWinRow = nil
    local function syncRejoinRows()
        local on = Config.AutoRejoinDelayOn == true
        for _, row in ipairs(delayRows) do
            row.Visible = on
        end
        if minPlayerRow then
            minPlayerRow.Visible = Config.AutoRejoinMinPlayersOn == true
        end
        if minWinRow then
            minWinRow.Visible = Config.AutoRejoinMinWinsOn == true
        end
        rejoinModule:resize()
    end

    makeDropdownRow(rejoinModule.Inner, 2, "Activate after duration", {
        { value = false, label = "OFF" },
        { value = true, label = "ON" },
    }, function()
        return Config.AutoRejoinDelayOn == true
    end, function(value)
        Config.AutoRejoinDelayOn = value == true
        syncRejoinRows()
        if value == true and Config.AutoRejoin and autoRejoinForce then
            autoRejoinForce()
        end
    end, {
        triggerWidth = 52,
        itemHeight = 22,
        rowHeight = 34,
        wrapLabel = true,
        labelSize = 8,
        format = function(value)
            return value and "ON" or "OFF"
        end,
    })

    local function delayFieldChanged()
        if Config.AutoRejoin and Config.AutoRejoinDelayOn and autoRejoinForce then
            autoRejoinForce()
        end
    end

    delayRows[1] = makeNumberInputRow(rejoinModule.Inner, 3, "Hours:", function()
        return Config.AutoRejoinHours
    end, function(value)
        Config.AutoRejoinHours = value
    end, delayFieldChanged)
    delayRows[2] = makeNumberInputRow(rejoinModule.Inner, 4, "Minutes:", function()
        return Config.AutoRejoinMinutes
    end, function(value)
        Config.AutoRejoinMinutes = value
    end, delayFieldChanged)
    delayRows[3] = makeNumberInputRow(rejoinModule.Inner, 5, "Seconds:", function()
        return Config.AutoRejoinSeconds
    end, function(value)
        Config.AutoRejoinSeconds = value
    end, delayFieldChanged)

    makeToggleRow(rejoinModule.Inner, 6, "Player amount", function()
        return Config.AutoRejoinMinPlayersOn == true
    end, function(on)
        Config.AutoRejoinMinPlayersOn = on == true
    end, function()
        syncRejoinRows()
    end)

    minPlayerRow = makeSliderRow(rejoinModule.Inner, 7, {
        name = "MinimumPlayers",
        label = "Minimum player amount (PRIORITY)",
        min = 1,
        max = 10,
        wrapLabel = true,
        height = 56,
        getValue = function()
            return math.clamp(tonumber(Config.AutoRejoinMinPlayers) or 3, 1, 10)
        end,
        setValue = function(value)
            Config.AutoRejoinMinPlayers = math.clamp(math.floor(value + 0.5), 1, 10)
        end,
        formatValue = function(value)
            return tostring(value) .. "/10"
        end,
    })

    makeToggleRow(rejoinModule.Inner, 8, "Player wins", function()
        return Config.AutoRejoinMinWinsOn == true
    end, function(on)
        Config.AutoRejoinMinWinsOn = on == true
    end, function()
        syncRejoinRows()
    end)

    minWinRow = makeNumberInputRow(rejoinModule.Inner, 9, "Minimum wins (PRIORITY)", function()
        return math.clamp(math.floor(tonumber(Config.AutoRejoinMinWins) or 1000), 1, 999999)
    end, function(value)
        Config.AutoRejoinMinWins = math.clamp(math.floor(value), 1, 999999)
    end, nil, {
        name = "MinimumWins",
        wrapLabel = true,
        height = 38,
        labelSize = 8,
        boxWidth = 58,
        minValue = 1,
        maxValue = 999999,
    })
    syncRejoinRows()
end

Loader.Step(64, "Loading Movement & Other tabs...")

--==== Movement ====--
do
    local autoWalkModule = makeModule(movementPage, 1, "Auto Walk", {
        toggleKey = "AutoWalk",
        onToggle = function(on)
            if not on and autoWalkReset then autoWalkReset() end
        end,
    })
    makeDropdownRow(autoWalkModule.Inner, 1, "Follow Ball", {
        { value = false, label = "OFF" },
        { value = true, label = "FOLLOW BALL" },
    }, function()
        return Config.FollowBall
    end, function(value)
        Config.FollowBall = value
    end, {
        triggerWidth = 64,
        itemHeight = 22,
        format = function(value)
            return value and "ON" or "OFF"
        end,
    })
end

do
    -- Walk Speed keeps its module + pill and gains two controls:
    --   Preset - a dropdown of common speeds
    --   Speed  - the dbTools-style [-][value][+] stepper (step 5, 1..500)
    local walkSpeedPresetRefresh = function() end
    local walkSpeedStepperRefresh = function() end

    local walkSpeedModule = makeModule(movementPage, 2, "Walk Speed", {
        toggleKey = "WalkSpeedOn",
        onToggle = function(on)
            if not on and walkSpeedReset then
                walkSpeedReset()
            end
            if walkSpeedPresetRefresh then walkSpeedPresetRefresh() end
        end,
    })

    local SPEED_PRESETS = {
        { value = 16, label = "WALK | 16", short = "WALK" },
        { value = 26, label = "DEFAULT | 26", short = "DEFAULT" },
        { value = 40, label = "FAST | 40", short = "FAST" },
        { value = 60, label = "TURBO | 60", short = "TURBO" },
        { value = 100, label = "INSANE | 100", short = "INSANE" },
    }

    local _, presetRefresh = makeDropdownRow(
        walkSpeedModule.Inner,
        1,
        "Preset",
        SPEED_PRESETS,
        function()
            return Config.WalkSpeed
        end,
        function(value)
            Config.WalkSpeed = math.clamp(value, 1, 500)
            walkSpeedStepperRefresh()
        end,
        {
            triggerWidth = 64,
            itemHeight = 22,
            format = function(_, option)
                return option and option.short or "CUSTOM"
            end,
        }
    )
    walkSpeedPresetRefresh = presetRefresh

    local _, stepperRefresh = makeStepperRow(walkSpeedModule.Inner, 2, "Speed", function()
        return tostring(Config.WalkSpeed)
    end, function(direction)
        Config.WalkSpeed = math.clamp(Config.WalkSpeed + direction * 5, 1, 500)
        walkSpeedPresetRefresh()
    end)
    walkSpeedStepperRefresh = stepperRefresh
end

local yLockStepperRefresh
local yLockModule = makeModule(movementPage, 3, "Y Lock", {
    toggleKey = "YLock",
    onToggle = function(on)
        if on then
            local character = LocalPlayer.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            if root then Config.YTarget = math.floor(root.Position.Y - 3 + 0.5) end
        elseif yLockReset then
            yLockReset()
        end
        if yLockStepperRefresh then yLockStepperRefresh() end
    end,
})
local _, yStepperRefresh = makeStepperRow(yLockModule.Inner, 1, "Level", function()
    return Config.YTarget and tostring(Config.YTarget) or "AUTO"
end, function(direction)
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local base = Config.YTarget or (root and math.floor(root.Position.Y - 3 + 0.5)) or 0
    Config.YTarget = math.clamp(base + direction, -1000, 5000)
end)
yLockStepperRefresh = yStepperRefresh

--==== Other ====--
makeSimpleToggle(otherPage, 1, "Name Tags", "NameTags", function(on)
    if on then
        if nameTagsRefresh then nameTagsRefresh() end
    elseif nameTagsReset then
        nameTagsReset()
    end
end)

makeSimpleToggle(otherPage, 4, "Auto Play", "AutoPlay")

makeSimpleToggle(otherPage, 5, "Disable 3D", "Disable3D", function(on)
    if disable3DApply then disable3DApply(on) end
end)

local playersModule = makeModule(otherPage, 2, "Players", {})
local playersList = new("Frame", {
    Name = "List",
    LayoutOrder = 1,
    Size = UDim2.new(1, 0, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1,
}, playersModule.Inner)
new("UIListLayout", {
    Padding = UDim.new(0, 3),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, playersList)
playersModule.onOpen = function()
    if refreshPlayersUI then refreshPlayersUI() end
end

local positionsModule = makeModule(otherPage, 3, "Positions", {})
local savePositionButton = new("TextButton", {
    LayoutOrder = 1,
    Size = UDim2.new(1, 0, 0, 21),
    BackgroundColor3 = Theme.accent,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Text = "Save Current Position",
    Font = Enum.Font.GothamBold,
    TextSize = 8,
    TextColor3 = Theme.bg,
}, positionsModule.Inner)
round(savePositionButton, 4)
local positionsList = new("Frame", {
    Name = "List",
    LayoutOrder = 2,
    Size = UDim2.new(1, 0, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1,
}, positionsModule.Inner)
new("UIListLayout", {
    Padding = UDim.new(0, 3),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, positionsList)
positionsModule.onOpen = function()
    if refreshPositionsUI then refreshPositionsUI() end
end

--==== Dynamic list renderers ====--
local function clearRows(container)
    for _, child in ipairs(container:GetChildren()) do
        if child:IsA("GuiObject") then child:Destroy() end
    end
end

refreshPlayersUI = function()
    clearRows(playersList)
    local players = Players:GetPlayers()
    local shown = 0
    for _, player in ipairs(players) do
        if player ~= LocalPlayer then
            shown = shown + 1
            local row = new("Frame", {
                LayoutOrder = shown,
                Size = UDim2.new(1, 0, 0, 20),
                BackgroundColor3 = Theme.row,
                BorderSizePixel = 0,
            }, playersList)
            round(row, 4)

            local tp = new("TextButton", {
                Size = UDim2.fromOffset(30, 16),
                Position = UDim2.fromOffset(2, 2),
                BackgroundColor3 = Theme.accent,
                BorderSizePixel = 0,
                AutoButtonColor = false,
                Text = "TP",
                Font = Enum.Font.GothamBold,
                TextSize = 8,
                TextColor3 = Theme.bg,
            }, row)
            round(tp, 3)

            local selected = Config.FollowEnabled and Config.FollowUserId == player.UserId
            local follow = new("TextButton", {
                Size = UDim2.new(1, -36, 0, 16),
                Position = UDim2.fromOffset(34, 2),
                BackgroundColor3 = selected and Theme.on or Theme.off,
                BorderSizePixel = 0,
                AutoButtonColor = false,
                Text = player.DisplayName,
                Font = Enum.Font.GothamMedium,
                TextSize = 8,
                TextColor3 = Theme.text,
                TextXAlignment = Enum.TextXAlignment.Left,
            }, row)
            round(follow, 3)
            new("UIPadding", { PaddingLeft = UDim.new(0, 5) }, follow)

            connect(tp.MouseButton1Click, function()
                if followReset then followReset() end
                local myRoot = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local targetRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
                if myRoot and targetRoot then
                    myRoot.CFrame = targetRoot.CFrame
                end
                refreshPlayersUI()
            end)

            connect(follow.MouseButton1Click, function()
                if Config.FollowEnabled and Config.FollowUserId == player.UserId then
                    if followReset then followReset() end
                else
                    Config.FollowEnabled = true
                    Config.FollowUserId = player.UserId
                end
                refreshPlayersUI()
            end)
        end
    end
    if shown == 0 then
        local label = new("TextLabel", {
            LayoutOrder = 1,
            Size = UDim2.new(1, 0, 0, 18),
            BackgroundTransparency = 1,
            Font = Enum.Font.Gotham,
            Text = "No other players",
            TextSize = 8,
            TextColor3 = Theme.muted,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, playersList)
        label.Name = "Empty"
    end
    playersModule:resize()
end

refreshPositionsUI = function()
    clearRows(positionsList)
    for index, saved in ipairs(savedPositions) do
        local row = new("Frame", {
            LayoutOrder = index,
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundColor3 = Theme.row,
            BorderSizePixel = 0,
        }, positionsList)
        round(row, 4)

        new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(6, 0),
            Size = UDim2.new(1, -70, 1, 0),
            Font = Enum.Font.Gotham,
            Text = saved.name,
            TextSize = 8,
            TextColor3 = Theme.text,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, row)

        local active = activePosition == saved
        local tp = new("TextButton", {
            Size = UDim2.fromOffset(30, 16),
            Position = UDim2.new(1, -55, 0.5, -8),
            BackgroundColor3 = active and Theme.accent or Theme.on,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = active and "ON" or "TP",
            Font = Enum.Font.GothamBold,
            TextSize = 8,
            TextColor3 = Theme.bg,
        }, row)
        round(tp, 3)
        connect(tp.MouseButton1Click, function()
            -- First click starts teleporting to this saved spot every frame;
            -- clicking the same row again stops it. Clicking another row
            -- switches the lock to that position.
            if activePosition == saved then
                activePosition = nil
            else
                activePosition = saved
                local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if root then root.CFrame = saved.cf end
            end
            refreshPositionsUI()
        end)

        local remove = new("TextButton", {
            Size = UDim2.fromOffset(20, 16),
            Position = UDim2.new(1, -22, 0.5, -8),
            BackgroundColor3 = Theme.danger,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = "X",
            Font = Enum.Font.GothamBold,
            TextSize = 8,
            TextColor3 = Theme.text,
        }, row)
        round(remove, 3)
        connect(remove.MouseButton1Click, function()
            if activePosition == saved then activePosition = nil end
            table.remove(savedPositions, index)
            refreshPositionsUI()
        end)
    end
    positionsModule:resize()
end

connect(savePositionButton.MouseButton1Click, function()
    local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    table.insert(savedPositions, {
        name = "Position " .. (#savedPositions + 1),
        cf = root.CFrame,
    })
    refreshPositionsUI()
end)

connect(Players.PlayerAdded, function()
    if playersModule.Open then refreshPlayersUI() end
end)
connect(Players.PlayerRemoving, function(player)
    if Config.FollowUserId == player.UserId then
        Config.FollowEnabled = false
        Config.FollowUserId = nil
    end
    if playersModule.Open then refreshPlayersUI() end
end)
Loader.Step(76, "Binding input & ball detection...")

--==== Input: mobile-safe parry tap ====--
-- Sends real touch input on phones/tablets (never synthetic mouse/keyboard,
-- which makes Roblox/game switch the mobile HUD to the PC layout).
local IS_TOUCH_DEVICE = false
do
    local ok, plat = pcall(function() return UserInputService:GetPlatform() end)
    if ok and plat then
        IS_TOUCH_DEVICE = (plat == Enum.Platform.Android or plat == Enum.Platform.iOS
            or plat == Enum.Platform.WindowsPhone)
    end
    if not IS_TOUCH_DEVICE then
        IS_TOUCH_DEVICE = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
    end
end

--==== Mobile camera-touch guard ====--
-- Injected taps are real touches. If one lands while the player is dragging
-- the camera, Roblox can read it as a second finger (pinch-zoom) and stop the
-- drag. Track real fingers and prefer tapping the game's own parry button.
local liveTouches = {}
local lastInjectAt = 0
local lastInjectPos = Vector3.new(0, 0, 0)
local thumbFrameCache, thumbFrameScanAt = nil, 0

local function getThumbFrame(now)
    if thumbFrameCache and thumbFrameCache.Parent and thumbFrameCache.Visible then
        return thumbFrameCache
    end
    now = now or os.clock()
    if now < thumbFrameScanAt then return thumbFrameCache end
    thumbFrameScanAt = now + 2
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    local touchGui = pg and pg:FindFirstChild("TouchGui")
    local touchFrame = touchGui and touchGui:FindFirstChild("TouchControlFrame")
    thumbFrameCache = nil
    if touchFrame then
        thumbFrameCache = touchFrame:FindFirstChild("DynamicThumbstickFrame")
            or touchFrame:FindFirstChild("ThumbstickFrame")
    end
    return thumbFrameCache
end

local function inThumbstickArea(pos)
    local f = getThumbFrame()
    if not f then return false end
    local ap, sz = f.AbsolutePosition, f.AbsoluteSize
    return pos.X >= ap.X and pos.Y >= ap.Y
        and pos.X <= ap.X + sz.X and pos.Y <= ap.Y + sz.Y
end

local function trackTouchBegan(input, gameProcessed)
    if input.UserInputType ~= Enum.UserInputType.Touch then return end
    if gameProcessed then return end
    if os.clock() - lastInjectAt < 0.15
        and (input.Position - lastInjectPos).Magnitude < 8 then
        return
    end
    liveTouches[input] = {
        last = os.clock(),
        joy = inThumbstickArea(input.Position),
    }
end

local function trackTouchMoved(input, gameProcessed)
    if input.UserInputType ~= Enum.UserInputType.Touch then return end
    if gameProcessed then return end
    local now = os.clock()
    if now - lastInjectAt < 0.05
        and (input.Position - lastInjectPos).Magnitude < 4 then
        return
    end
    local rec = liveTouches[input]
    if rec then
        rec.last = now
    else
        liveTouches[input] = {
            last = now,
            joy = inThumbstickArea(input.Position),
        }
    end
end

local function trackTouchEnded(input)
    if input.UserInputType ~= Enum.UserInputType.Touch then return end
    liveTouches[input] = nil
end

connect(UserInputService.InputBegan, trackTouchBegan)
connect(UserInputService.InputChanged, trackTouchMoved)
connect(UserInputService.InputEnded, trackTouchEnded)

local function cameraTouchActive()
    local now = os.clock()
    local active = false
    for input, rec in pairs(liveTouches) do
        if now - rec.last > 10 then
            liveTouches[input] = nil
        elseif not rec.joy and now - rec.last <= 0.35 then
            active = true
        end
    end
    return active
end

--==== Camera input pause (only needed when no parry button is found) ====--
local CAMERA_MUTE_TIME = 0.04
local CAMERA_TAP_INTERVAL = 0.1
local cameraInput = nil
local cameraInputChecked = false
local cameraMuted = false
local cameraMuteOwned = false
local cameraMuteUntil = 0
local lastCameraTapAt = -1e9

local function getCameraInput()
    if cameraInput then return cameraInput end
    if cameraInputChecked then return nil end

    local ci = nil
    local sawPlayerScripts = false
    pcall(function()
        local ps = LocalPlayer:FindFirstChild("PlayerScripts")
        sawPlayerScripts = ps ~= nil
        local pm = ps and ps:FindFirstChild("PlayerModule")
        local cm = pm and pm:FindFirstChild("CameraModule")
        ci = cm and cm:FindFirstChild("CameraInput")
        if not ci and ps then
            for _, m in ipairs(ps:GetDescendants()) do
                if m:IsA("ModuleScript") and m.Name == "CameraInput" then
                    ci = m
                    break
                end
            end
        end
    end)
    if not ci then
        if sawPlayerScripts then cameraInputChecked = true end
        return nil
    end
    cameraInputChecked = true

    local function tryRequire(req)
        if type(req) ~= "function" then return nil end
        local ok, mod = pcall(req, ci)
        if ok and type(mod) == "table" then return mod end
        return nil
    end

    local mod = tryRequire(require)
    if not mod and type(getrenv) == "function" then
        pcall(function()
            local env = getrenv()
            mod = tryRequire(env and env.require)
        end)
    end
    if type(mod) == "table" and type(mod.setInputEnabled) == "function" then
        cameraInput = mod
    end
    return cameraInput
end

local function restoreCameraInput()
    if not cameraMuted then return end
    cameraMuted = false
    if cameraMuteOwned and cameraInput then
        pcall(cameraInput.setInputEnabled, true)
    end
    cameraMuteOwned = false
end

local function muteCameraInput()
    if cameraMuted then return true end
    local ci = getCameraInput()
    if not ci then return false end

    local wasEnabled = true
    if type(ci.getInputEnabled) == "function" then
        local ok, en = pcall(ci.getInputEnabled)
        if ok then wasEnabled = en ~= false end
    end
    if not wasEnabled then
        cameraMuted = true
        cameraMuteOwned = false
        cameraMuteUntil = os.clock() + CAMERA_MUTE_TIME
        return true
    end
    local ok = pcall(ci.setInputEnabled, false)
    if not ok then return false end
    cameraMuted = true
    cameraMuteOwned = true
    cameraMuteUntil = os.clock() + CAMERA_MUTE_TIME
    return true
end

--==== Find the game's own parry button + cooldown state ====--
local PARRY_BUTTON_NAMES = {
    { "parry", 100 },
    { "deflect", 80 },
    { "block", 60 },
    { "shield", 50 },
}
local parryButton, parryButtonNextScan = nil, 0
local cdButton, cdButtonNextScan = nil, 0
local parryDeepScanAt = 0

local function scoreParryButton(d)
    if not d:IsA("GuiButton") then return 0 end
    if gui and gui.Parent and d:IsDescendantOf(gui) then return 0 end
    if not d.Visible then return 0 end
    local sz = d.AbsoluteSize
    if sz.X < 8 or sz.Y < 8 then return 0 end
    local name = string.lower(d.Name)
    for _, pair in ipairs(PARRY_BUTTON_NAMES) do
        if string.find(name, pair[1], 1, true) then return pair[2] end
    end
    return 0
end

local function scanParryButton()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return nil end
    local best, bestScore = nil, 0
    local function consider(d)
        local s = scoreParryButton(d)
        if s > bestScore then best, bestScore = d, s end
    end
    local ib = pg:FindFirstChild("INPUT_BUTTONS")
    if ib then
        for _, d in ipairs(ib:GetDescendants()) do consider(d) end
    end
    if not best and os.clock() >= parryDeepScanAt then
        -- Deep scan is heavy, so it runs at most once every 10 seconds and
        -- only while the button has not been found yet.
        parryDeepScanAt = os.clock() + 10
        for _, d in ipairs(pg:GetDescendants()) do consider(d) end
    end
    return best
end

local function hasCooldownFields(b)
    if typeof(b) ~= "Instance" then return false end
    for _, field in ipairs({ "IsOnCooldown", "CooldownFrame" }) do
        local ok, value = pcall(rawget, b, field)
        if not ok or value == nil then
            ok, value = pcall(function() return b[field] end)
        end
        if not ok or value == nil then return false end
    end
    return true
end

local function nameScore(name)
    local lower = string.lower(name)
    for _, pair in ipairs(PARRY_BUTTON_NAMES) do
        if string.find(lower, pair[1], 1, true) then return pair[2] end
    end
    return 0
end

local function scanCooldownButton()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    local ib = pg and pg:FindFirstChild("INPUT_BUTTONS")
    if not ib then return nil end
    local fallback = nil
    for _, child in ipairs(ib:GetChildren()) do
        local function consider(b)
            if not hasCooldownFields(b) then return false end
            local score = nameScore(b.Name)
            if score > 0 then
                cdButton = b
                return true
            end
            if not fallback then fallback = b end
            return false
        end
        if consider(child) then return cdButton end
        for _, sub in ipairs(child:GetChildren()) do
            if consider(sub) then return cdButton end
        end
    end
    return fallback
end

local function refreshGuiButtons(now)
    if (not parryButton or not parryButton.Parent or not parryButton.Visible)
        and now >= parryButtonNextScan then
        parryButtonNextScan = now + 2
        parryButton = scanParryButton()
    end
    if (not cdButton or not cdButton.Parent) and now >= cdButtonNextScan then
        cdButtonNextScan = now + 1.5
        cdButton = scanCooldownButton()
    end
end

local function buttonOnCooldown(btn)
    if not btn or not btn.Parent then return false end
    local ok, cd = pcall(rawget, btn, "IsOnCooldown")
    if not ok then
        ok, cd = pcall(function() return btn.IsOnCooldown end)
    end
    return ok and cd == true
end

local function gameOnCooldown()
    -- Prefer the real parry button's cooldown flag; fall back to the detected
    -- ability button. If neither exposes one, only our own tap floor applies.
    if buttonOnCooldown(parryButton) then return true end
    if cdButton ~= parryButton and buttonOnCooldown(cdButton) then return true end
    return false
end

-- Cooldown-aware input gating (ported from autoparry.lua): if the game
-- exposes the parry button's cooldown and it is still active, the local
-- parry input is suppressed unless the ball is in our face.
local function inputReady()
    if not Config.CooldownAware then return true end
    if cdButton and buttonOnCooldown(cdButton) then return false end
    return true
end

--==== Tap / click injection ====--
local touchSeq = 0

local function tapAt(x, y)
    lastInjectAt = os.clock()
    lastInjectPos = Vector3.new(x, y, 0)
    touchSeq = touchSeq % 100000 + 1
    local id = touchSeq
    pcall(function()
        VirtualInputManager:SendTouchEvent(id, Enum.UserInputState.Begin.Value, x, y)
    end)
    pcall(function()
        VirtualInputManager:SendTouchEvent(id, Enum.UserInputState.End.Value, x, y)
    end)
end

-- Center of the screen is the normal "tap anywhere" parry spot. If our window
-- is sitting over that point, shift sideways so the tap is not eaten by it.
local function safeTapPoint()
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
    local x, y = vp.X * 0.5, vp.Y * 0.5
    if gui and gui.Parent and win and win.Visible then
        local ap, sz = win.AbsolutePosition, win.AbsoluteSize
        if x >= ap.X - 12 and x <= ap.X + sz.X + 12
            and y >= ap.Y - 12 and y <= ap.Y + sz.Y + 12 then
            local right = ap.X + sz.X + 24
            if right <= vp.X - 24 then
                x = right
            elseif ap.X - 24 >= 24 then
                x = ap.X - 24
            end
        end
    end
    return x, y
end

local function sendTouchTap(priority)
    local now = os.clock()
    -- The game's own parry button is always the safest target: GUI touches
    -- never reach the camera, never look like a second drag finger, and never
    -- switch the touch HUD to a desktop layout.
    local btn = parryButton
    if btn and btn.Parent and btn.Visible then
        local ap, sz = btn.AbsolutePosition, btn.AbsoluteSize
        tapAt(ap.X + sz.X * 0.5, ap.Y + sz.Y * 0.5)
        return
    end
    if cameraTouchActive() then
        if not priority and now - lastCameraTapAt < CAMERA_TAP_INTERVAL then
            return
        end
        lastCameraTapAt = now
        muteCameraInput()
    end
    local x, y = safeTapPoint()
    tapAt(x, y)
end

local function mouseTap()
    pcall(function()
        VirtualInputManager:SendMouseButtonEvent(0, 0, 0, true, game, 0)
    end)
    pcall(function()
        VirtualInputManager:SendMouseButtonEvent(0, 0, 0, false, game, 0)
    end)
end

-- Fire the game's own deflect input. This runs the real client handler and
-- deflect request with no screen tap, so it also works when the window is
-- minimised, unfocused, or an unusual size.
local deflectInputBindable = nil

local function resolveDeflectInput()
    if deflectInputBindable then return deflectInputBindable end
    local ok, module = pcall(function()
        local replicatedFirst = game:GetService("ReplicatedFirst")
        local core = replicatedFirst:FindFirstChild("Core")
        return core and core:FindFirstChild("Inputs")
    end)
    if not ok or not module then return nil end
    local okReq, inputs = pcall(require, module)
    if not okReq or type(inputs) ~= "table" then return nil end
    local deflect = inputs.Deflect
    local input = type(deflect) == "table" and deflect.Input or nil
    local pressed = type(input) == "table" and rawget(input, "Pressed") or nil
    local bindable = type(pressed) == "table" and rawget(pressed, "Bindable") or nil
    if bindable then
        deflectInputBindable = bindable
        return bindable
    end
    return nil
end

local function fireDeflectInput()
    local bindable = resolveDeflectInput()
    if not bindable then return false end
    local ok = pcall(function() bindable:Fire() end)
    if not ok then
        deflectInputBindable = nil
        return false
    end
    lastInjectAt = os.clock()
    return true
end

local function parryClick(priority)
    if Config.AutoCurve and autoCurveOnParry then autoCurveOnParry() end
    if fireDeflectInput() then return end
    if IS_TOUCH_DEVICE then
        sendTouchTap(priority)
    else
        mouseTap()
    end
end

--==== Live RoundSettings timings ====--
-- The game keeps round timings and speed limits as attributes on
-- ReplicatedStorage.RoundSettings.Configuration. Read that instance directly
-- (no require) so loading can never yield on the game's module dependency
-- chain, while still following live round changes.
local LIVE_TIMING_DEFAULTS = {
    BallDeflectCooldown = 1.3,
    BallDeflectBlockTime = 0.7,
    BallMaxSpeed = 400,
    MinBallSpeedCap = 12000,
    BallSpeedCapMult = 30,
}
local roundSettingsConfig = nil
local roundSettingsNextTry = 0
local liveTimingsNextRefresh = 0
local liveTimings = {
    DeflectCooldown = LIVE_TIMING_DEFAULTS.BallDeflectCooldown,
    DeflectBlockTime = LIVE_TIMING_DEFAULTS.BallDeflectBlockTime,
    BallMaxSpeed = LIVE_TIMING_DEFAULTS.BallMaxSpeed,
    BallSpeedCap = LIVE_TIMING_DEFAULTS.MinBallSpeedCap,
}
local MAX_BALL_SPEED = LIVE_TIMING_DEFAULTS.MinBallSpeedCap

local function ensureRoundSettings(now)
    if roundSettingsConfig then return true end
    if now < roundSettingsNextTry then return false end
    roundSettingsNextTry = now + 2
    local module = ReplicatedStorage:FindFirstChild("RoundSettings")
    if not module then return false end
    roundSettingsConfig = module:FindFirstChild("Configuration") or module
    liveTimingsNextRefresh = 0
    return true
end

local function roundSettingNumber(name, fallback, requirePositive)
    if roundSettingsConfig then
        local ok, value = pcall(function() return roundSettingsConfig:GetAttribute(name) end)
        if ok and type(value) == "number" and value == value
            and value >= 0 and (not requirePositive or value > 0) then
            return value
        end
    end
    return fallback
end

local function refreshLiveTimings(now, force)
    now = now or os.clock()
    if not force and now < liveTimingsNextRefresh then return liveTimings end
    liveTimingsNextRefresh = now + 0.25
    if ensureRoundSettings(now) then
        liveTimings.DeflectCooldown = roundSettingNumber(
            "BallDeflectCooldown",
            LIVE_TIMING_DEFAULTS.BallDeflectCooldown,
            true
        )
        liveTimings.DeflectBlockTime = roundSettingNumber(
            "BallDeflectBlockTime",
            LIVE_TIMING_DEFAULTS.BallDeflectBlockTime,
            false
        )
        liveTimings.BallMaxSpeed = roundSettingNumber(
            "BallMaxSpeed",
            LIVE_TIMING_DEFAULTS.BallMaxSpeed,
            true
        )
    else
        liveTimings.DeflectCooldown = LIVE_TIMING_DEFAULTS.BallDeflectCooldown
        liveTimings.DeflectBlockTime = LIVE_TIMING_DEFAULTS.BallDeflectBlockTime
        liveTimings.BallMaxSpeed = LIVE_TIMING_DEFAULTS.BallMaxSpeed
    end
    liveTimings.BallSpeedCap = math.max(
        LIVE_TIMING_DEFAULTS.MinBallSpeedCap,
        liveTimings.BallMaxSpeed * LIVE_TIMING_DEFAULTS.BallSpeedCapMult
    )
    MAX_BALL_SPEED = liveTimings.BallSpeedCap
    return liveTimings
end

refreshLiveTimings(0, true)

--==== Detection core (self-contained, ported from the autoparry.lua logic) ====--
local BALL_NAME = "Part"
local SAMPLE_COUNT = 10
local VELOCITY_WINDOW = 0.09
local HORIZON = 0.35
local SIM_RATE = 240
local SIM_DT = 1 / SIM_RATE
local HALF_DT_SQ = 0.5 * SIM_DT * SIM_DT
local SIM_STEPS = math.max(6, math.floor(HORIZON * SIM_RATE))
local LATENCY_LEAD = 0.03
local CATCH_MARGIN = 0.001
local FAR_CUTOFF_MARGIN = 1
local CPA_TOLERANCE = 1.0
local ACCEL_SMOOTH = 0.45
local PLAYER_ACCEL_SMOOTH = 0.15
local ACCEL_MAX = 500000
local CURVE_SNAP_COS = 0.95
local MAX_PLAYER_ACCEL = 3500
local MAX_HIT_RADIUS = 45
local CONTACT_MULT = 1.05
local FACE_FACTOR = 7.5 / 14.5
local CLOSE_RATIO = 14 / 14.5
local CLASH_RATIO = 13.5 / 14.5
local MOVING_RADIUS_BOOST = 1.05
local MIN_MOVING_SPEED = 1
local CURVE_RADIUS_BOOST = 1.35
local CURVE_THRESHOLD = 800
local BLANT_MIN_SPEED = 2
local REFIRE_FLOOR = 0.2
-- Clash tuning (hardcoded, no UI). The normal engine stays precise; these
-- add a fast close-range clash path from basicAP and stizzyAP.
local CLASH_HOLD = 0.85 -- hold window after a close deflect (seconds)
local CLASH_REFIRE = 0.1 -- shorter refire floor inside a real close clash
local CLASH_FAST_RANGE = 5 -- clash radius + this = fast clash range
local CLASH_URGENT_RANGE = 3 -- clash radius + this = urgent hold range
local CLASH_FAST_SPEED = 150 -- ball speed that counts as "very fast"
local CLASH_POST_DEFLECT = 0.75 -- short window after our own deflect
local CLASH_CATCH_MAX_TTI = 0.25 -- max time to impact for the clash catch
local CLASH_CATCH_MIN_CLOSING = 20 -- min closing speed for the clash catch
local CLASH_NEAREST_PLAYER = 30 -- close clash needs an opponent this close
local CLASH_RECENT_COUNT = 2 -- deflects needed in the recent window
local CLASH_RECENT_WINDOW = 2.5 -- recent deflect window (seconds)

local function isFiniteVector(v)
    return typeof(v) == "Vector3"
        and v.X == v.X and v.Y == v.Y and v.Z == v.Z
        and math.abs(v.X) < 1e7
        and math.abs(v.Y) < 1e7
        and math.abs(v.Z) < 1e7
end

local function clampMagnitude(v, maxMag)
    local mag = v.Magnitude
    if mag > maxMag and mag > 0 then
        return v.Unit * maxMag
    end
    return v
end

--==== Target helpers (fallback when the ball module hook is unavailable) ====--
local entries = {}

local function isTargeted()
    local character = LocalPlayer.Character
    if not character then return false end

    local highlight = character:FindFirstChild("Highlight")
    if highlight and highlight:IsA("Highlight") then
        if highlight.Enabled == false then return false end
        return highlight.FillTransparency < 0.99
    end
    for _, child in ipairs(character:GetChildren()) do
        if child:IsA("Highlight") and child.Enabled ~= false
            and child.FillTransparency < 0.99 then
            return true
        end
    end
    return false
end

--==== Ball entries ====--

local function newEntry(body)
    return {
        Body = body,
        TargetsMe = false,
        TargetKnown = false,
        Phasing = false,
        Pos = nil,
        Vel = Vector3.zero,
        Acc = Vector3.zero,
        LastTrackPos = nil,
        LastTrackAt = 0,
        LastTrackFromHook = false,
        HookTime = -math.huge,
        -- fallback position tracker
        Samples = {},
        Head = 0,
        Count = 0,
        LastSamplePos = nil,
        FallbackVelAt = 0,
        LastFire = -math.huge,
        ClashUntil = nil,
    }
end

local function getEntry(body)
    local e = entries[body]
    if not e then
        e = newEntry(body)
        entries[body] = e
    end
    return e
end

--==== Player motion tracker (acceleration compensation) ====--
local PM_N = 8
local playerMotion = {
    t = {}, x = {}, y = {}, z = {},
    head = 0, count = 0,
    vx = 0, vy = 0, vz = 0, speed = 0,
    ax = 0, ay = 0, az = 0, amag = 0,
}
for i = 1, PM_N do
    playerMotion.t[i] = 0
    playerMotion.x[i] = 0
    playerMotion.y[i] = 0
    playerMotion.z[i] = 0
end

local function resetPlayerMotion()
    for i = 1, PM_N do
        playerMotion.t[i] = 0
        playerMotion.x[i] = 0
        playerMotion.y[i] = 0
        playerMotion.z[i] = 0
    end
    playerMotion.head = 0
    playerMotion.count = 0
    playerMotion.vx, playerMotion.vy, playerMotion.vz = 0, 0, 0
    playerMotion.speed = 0
    playerMotion.ax, playerMotion.ay, playerMotion.az = 0, 0, 0
    playerMotion.amag = 0
end

local function updatePlayerMotion(now, vx, vy, vz)
    local pm = playerMotion
    local head = pm.head % PM_N + 1
    pm.head = head
    pm.t[head] = now
    pm.x[head] = vx
    pm.y[head] = vy
    pm.z[head] = vz
    if pm.count < PM_N then pm.count = pm.count + 1 end
    pm.vx, pm.vy, pm.vz = vx, vy, vz
    pm.speed = math.sqrt(vx * vx + vy * vy + vz * vz)
    if pm.count >= 2 then
        local prev1 = head % PM_N + 1
        local span = pm.t[head] - pm.t[prev1]
        if span > 1e-4 then
            local isp = 1 / span
            local rx = (pm.x[head] - pm.x[prev1]) * isp
            local ry = (pm.y[head] - pm.y[prev1]) * isp
            local rz = (pm.z[head] - pm.z[prev1]) * isp
            local rm2 = rx * rx + ry * ry + rz * rz
            if rm2 < ACCEL_MAX * ACCEL_MAX then
                local pmag = pm.amag
                local cosA = 1
                if pmag > 1 and rm2 > 1 then
                    cosA = (pm.ax * rx + pm.ay * ry + pm.az * rz) / (pmag * math.sqrt(rm2))
                end
                if cosA < CURVE_SNAP_COS then
                    pm.ax, pm.ay, pm.az = rx, ry, rz
                else
                    local sm = PLAYER_ACCEL_SMOOTH
                    local inm = 1 - sm
                    pm.ax = pm.ax * inm + rx * sm
                    pm.ay = pm.ay * inm + ry * sm
                    pm.az = pm.az * inm + rz * sm
                end
                pm.amag = math.sqrt(pm.ax * pm.ax + pm.ay * pm.ay + pm.az * pm.az)
            end
        end
    end
end

--==== Ball module hook: exact ball state (target, position, velocity, curve) ====--
-- Hooks the game's ball render function so TargetUserId/Position/Velocity/
-- isPhasingThrough are read directly. Wrapped in pcalls and shared through _G
-- so reloading this script never stacks hooks.
local HOOK_KEY = "__AutoParryScratchV2_BallHook"
local hookShared = rawget(_G, HOOK_KEY)
if type(hookShared) ~= "table" then
    hookShared = { Handler = nil, Target = nil, Wrapper = nil }
    rawset(_G, HOOK_KEY, hookShared)
end

local function hookInstalled()
    local target = hookShared.Target
    return target ~= nil and hookShared.Wrapper ~= nil
        and target.Render == hookShared.Wrapper
end

local function findRenderTable(module)
    local function search(t)
        if type(t) ~= "table" then return nil end
        if type(t.Render) == "function" then return t end
        for _, v in pairs(t) do
            if type(v) == "table" and type(v.Render) == "function" then return v end
        end
        return nil
    end
    local ok, up = pcall(debug.getupvalues, module)
    return (ok and search(up)) or search(module)
end

local function candidateBallModules()
    local list, seen = {}, {}
    local function add(inst)
        if typeof(inst) ~= "Instance" then return end
        if seen[inst] then return end
        if not inst:IsA("ModuleScript") then return end
        if not string.match(inst.Name, "lBall") then return end
        seen[inst] = true
        list[#list + 1] = inst
    end
    local function scan(iter, source)
        if type(iter) ~= "table" then
            RuntimeLog.Log("HOOK", "candidates: " .. source .. " not a table")
            return
        end
        local scanBegan = os.clock()
        RuntimeLog.Log("HOOK", "candidates: " .. source .. " count=" .. tostring(#iter))
        for i = 1, #iter do
            add(iter[i])
            if i % 40 == 0 then task.wait() end
        end
        RuntimeLog.Log("HOOK", string.format("candidates: %s DONE list=%d cost=%.3fs",
            source, #list, os.clock() - scanBegan))
    end
    RuntimeLog.Log("HOOK", "candidates: getnilinstances BEGIN")
    pcall(function()
        if type(getnilinstances) ~= "function" then
            RuntimeLog.Log("HOOK", "candidates: getnilinstances unavailable")
            return
        end
        scan(getnilinstances(), "getnilinstances")
    end)
    if #list == 0 then
        RuntimeLog.Log("HOOK", "candidates: getloadedmodules BEGIN")
        pcall(function()
            if type(getloadedmodules) ~= "function" then
                RuntimeLog.Log("HOOK", "candidates: getloadedmodules unavailable")
                return
            end
            scan(getloadedmodules(), "getloadedmodules")
        end)
    end
    if #list == 0 then
        RuntimeLog.Log("HOOK", "candidates: ReplicatedStorage:GetDescendants BEGIN")
        pcall(function()
            scan(ReplicatedStorage:GetDescendants(), "ReplicatedStorage")
        end)
    end
    if #list == 0 then
        RuntimeLog.Log("HOOK", "candidates: PlayerScripts:GetDescendants BEGIN")
        pcall(function()
            local ps = LocalPlayer:FindFirstChild("PlayerScripts")
            if ps then scan(ps:GetDescendants(), "PlayerScripts") end
        end)
    end
    for i, c in ipairs(list) do
        RuntimeLog.Log("HOOK", string.format("candidate %d/%d name=%s full=%s",
            i, #list, tostring(c.Name), tostring(c.FullName)))
    end
    return list
end

local function installBallHook()
    RuntimeLog.Log("HOOK", "installBallHook entered; installed="
        .. tostring(hookInstalled()) .. " busy=" .. tostring(hookShared.Busy))
    if hookInstalled() then return true end
    if hookShared.Busy then return false end
    hookShared.Busy = true
    task.spawn(function()
        task.wait()
        pcall(function()
            local okList, list = pcall(candidateBallModules)
            RuntimeLog.Log("HOOK", "candidate scan done ok=" .. tostring(okList)
                .. " count=" .. tostring(okList and type(list) == "table" and #list or -1))
            if not okList or type(list) ~= "table" then return end
            for i, candidate in ipairs(list) do
                if not running or hookInstalled() then break end
                RuntimeLog.Log("HOOK", string.format("require %d/%d BEGIN %s",
                    i, #list, tostring(candidate.FullName)))
                local reqBegan = os.clock()
                local ok, module = pcall(require, candidate)
                RuntimeLog.Log("HOOK", string.format("require %d/%d END ok=%s type=%s cost=%.3fs err=%s",
                    i, #list, tostring(ok), type(module), os.clock() - reqBegan,
                    ok and "-" or tostring(module)))
                if ok and running then
                    local findBegan = os.clock()
                    local target = findRenderTable(module)
                    RuntimeLog.Log("HOOK", string.format("findRenderTable %d/%d found=%s cost=%.3fs",
                        i, #list, tostring(target ~= nil), os.clock() - findBegan))
                    if target and type(target.Render) == "function"
                        and target.Render ~= hookShared.Wrapper then
                        local original = target.Render
                        local function wrapper(state)
                            local handler = hookShared.Handler
                            if type(handler) == "function" then
                                pcall(handler, state)
                            end
                            return original(state)
                        end
                        target.Render = wrapper
                        hookShared.Target = target
                        hookShared.Wrapper = wrapper
                        RuntimeLog.Log("HOOK", "hook INSTALLED on " .. tostring(candidate.FullName))
                        break
                    end
                end
                task.wait()
            end
        end)
        hookShared.Busy = false
        RuntimeLog.Log("HOOK", "install worker done; installed=" .. tostring(hookInstalled()))
    end)
    return hookInstalled()
end

--==== Velocity tracking ====--
-- Hook path: called from the game's ball render with fresh state.
local function trackHookEntry(e, now, pos, engineVel)
    local lastT = e.LastTrackAt
    if lastT > 0 and e.LastTrackFromHook then
        local dt = now - lastT
        if dt >= 0.003 then
            local moved = (pos - e.LastTrackPos).Magnitude
            if moved > 60 and moved > MAX_BALL_SPEED * dt * 1.5 then
                -- Teleport/respawn: drop stale motion.
                e.Vel = Vector3.zero
                e.Acc = Vector3.zero
            else
                local newVel = nil
                if engineVel and engineVel.Magnitude > 0.01 then
                    newVel = clampMagnitude(engineVel, MAX_BALL_SPEED)
                else
                    local raw = (pos - e.LastTrackPos) / dt
                    if isFiniteVector(raw) and raw.Magnitude <= MAX_BALL_SPEED then
                        newVel = raw
                    end
                end
                if newVel then
                    local rawAcc = (newVel - e.Vel) / dt
                    local amag = rawAcc.Magnitude
                    if amag < ACCEL_MAX then
                        local pmag = e.Acc.Magnitude
                        local cosA = 1
                        if pmag > 1 and amag > 1 then
                            cosA = e.Acc:Dot(rawAcc) / (pmag * amag)
                        end
                        if cosA < CURVE_SNAP_COS then
                            e.Acc = rawAcc
                        else
                            e.Acc = e.Acc * (1 - ACCEL_SMOOTH) + rawAcc * ACCEL_SMOOTH
                        end
                    end
                    e.Vel = newVel
                end
            end
            e.LastTrackAt = now
            e.LastTrackPos = pos
        end
    else
        e.LastTrackAt = now
        e.LastTrackPos = pos
        e.LastTrackFromHook = true
        if engineVel and engineVel.Magnitude > 0.01 then
            e.Vel = clampMagnitude(engineVel, MAX_BALL_SPEED)
        end
    end
    e.Pos = pos
end

local function handleBallState(state)
    if not running or type(state) ~= "table" then return end
    local body = state.Body
    if typeof(body) ~= "Instance" or not body:IsA("BasePart") then return end

    local now = os.clock()
    local e = getEntry(body)
    e.HookTime = now
    e.Phasing = state.isPhasingThrough == true
    hookShared.BallBody = body
    hookShared.BallSeenAt = now

    local ownerId = tonumber(state.TargetUserId)
    if ownerId ~= nil then
        local owner = Players:GetPlayerByUserId(ownerId)
        e.TargetsMe = (owner == LocalPlayer)
        e.TargetKnown = true
    else
        e.TargetsMe = false
        e.TargetKnown = false
    end

    local pos = state.Position
    if typeof(pos) ~= "Vector3" or not isFiniteVector(pos) then
        local ok, p = pcall(function() return body.Position end)
        pos = ok and p or nil
    end
    if typeof(pos) == "Vector3" and isFiniteVector(pos) then
        local vel = state.Velocity
        if typeof(vel) ~= "Vector3" or not isFiniteVector(vel) then vel = nil end
        trackHookEntry(e, now, pos, vel)
    end
end
hookShared.Handler = handleBallState

--==== Fallback path: sample the ball part directly ====--
local function engineVelocity(body)
    local ok, velocity = pcall(function() return body.AssemblyLinearVelocity end)
    if not ok or not isFiniteVector(velocity) then return nil end
    local speed = velocity.Magnitude
    if speed <= 0.5 or speed > MAX_BALL_SPEED then return nil end
    return velocity
end

local function pushFallbackSample(e, now, pos)
    if e.LastSamplePos and (pos - e.LastSamplePos).Magnitude > 450 then
        for i = 1, SAMPLE_COUNT do e.Samples[i] = nil end
        e.Head = 0
        e.Count = 0
        e.FallbackVelAt = 0
        e.Acc = Vector3.zero
    end
    e.LastSamplePos = pos
    e.Head = e.Head % SAMPLE_COUNT + 1
    e.Count = math.min(e.Count + 1, SAMPLE_COUNT)
    e.Samples[e.Head] = { t = now, p = pos }
end

local function fitFallbackVelocity(e, now)
    local n, sumT, sumTT = 0, 0, 0
    local sumX, sumY, sumZ = 0, 0, 0
    local sumTX, sumTY, sumTZ = 0, 0, 0
    local minT, maxT = 0, 0
    local first = true
    for i = 1, SAMPLE_COUNT do
        local sample = e.Samples[i]
        if sample and now - sample.t <= VELOCITY_WINDOW then
            local t = sample.t - now
            n = n + 1
            sumT = sumT + t
            sumTT = sumTT + t * t
            sumX = sumX + sample.p.X
            sumY = sumY + sample.p.Y
            sumZ = sumZ + sample.p.Z
            sumTX = sumTX + t * sample.p.X
            sumTY = sumTY + t * sample.p.Y
            sumTZ = sumTZ + t * sample.p.Z
            if first then
                minT, maxT = t, t
                first = false
            else
                if t < minT then minT = t end
                if t > maxT then maxT = t end
            end
        end
    end
    if n < 2 or (maxT - minT) < 0.015 then return nil end
    local denom = n * sumTT - sumT * sumT
    if denom <= 1e-9 then return nil end
    local velocity = Vector3.new(
        (n * sumTX - sumT * sumX) / denom,
        (n * sumTY - sumT * sumY) / denom,
        (n * sumTZ - sumT * sumZ) / denom
    )
    if not isFiniteVector(velocity) or velocity.Magnitude > MAX_BALL_SPEED then return nil end
    return velocity
end

local function sampleFallbackEntry(e, now, pos)
    pushFallbackSample(e, now, pos)
    local fit = fitFallbackVelocity(e, now)
    local engine = engineVelocity(e.Body)
    local vel = nil
    if fit and engine then
        local hs, es = fit.Magnitude, engine.Magnitude
        local dot = 1
        if hs > 1e-3 and es > 1e-3 then
            dot = fit:Dot(engine) / (hs * es)
        end
        if dot > 0.35 and es >= hs * 0.35 and es <= hs * 2.5 then
            vel = engine
        else
            vel = fit
        end
    elseif fit then
        vel = fit
    elseif engine then
        vel = engine
    end

    if vel then
        local dt = now - e.FallbackVelAt
        if e.FallbackVelAt > 0 and dt >= 0.004 and dt < 0.15 and e.LastTrackFromHook == false then
            local rawAcc = (vel - e.Vel) / dt
            local amag = rawAcc.Magnitude
            if amag < ACCEL_MAX then
                local pmag = e.Acc.Magnitude
                local cosA = 1
                if pmag > 1 and amag > 1 then
                    cosA = e.Acc:Dot(rawAcc) / (pmag * amag)
                end
                if cosA < CURVE_SNAP_COS then
                    e.Acc = rawAcc
                else
                    e.Acc = e.Acc * (1 - ACCEL_SMOOTH) + rawAcc * ACCEL_SMOOTH
                end
            end
        end
        e.Vel = vel
        e.FallbackVelAt = now
    end
    e.Pos = pos
    e.Phasing = false
    e.LastTrackAt = now
    e.LastTrackFromHook = false
end

--==== Prediction ====--
-- Simulates relative motion (ball acceleration minus player acceleration)
-- until the ball enters the expanded hit sphere. Returns the hit time or nil.
local function predictHitTime(dx, dy, dz, dvx, dvy, dvz, dax, day, daz, radius, pax, pay, paz)
    local mag = math.sqrt(dx * dx + dy * dy + dz * dz)
    if mag <= radius then return 0 end
    local vmag = math.sqrt(dvx * dvx + dvy * dvy + dvz * dvz)
    local amag = math.sqrt(dax * dax + day * day + daz * daz)
    local reach = vmag * HORIZON + 0.5 * amag * HORIZON * HORIZON
    if mag - reach > radius + FAR_CUTOFF_MARGIN then return nil end

    local sx, sy, sz = dx, dy, dz
    local svx, svy, svz = dvx, dvy, dvz
    local sax, say, saz = dax - pax, day - pay, daz - paz
    local passedClosest = false
    local prevM2 = sx * sx + sy * sy + sz * sz
    local r2 = radius * radius

    for i = 1, SIM_STEPS do
        sx = sx + svx * SIM_DT + sax * HALF_DT_SQ
        sy = sy + svy * SIM_DT + say * HALF_DT_SQ
        sz = sz + svz * SIM_DT + saz * HALF_DT_SQ
        svx = svx + sax * SIM_DT
        svy = svy + say * SIM_DT
        svz = svz + saz * SIM_DT
        local m2 = sx * sx + sy * sy + sz * sz
        if m2 <= r2 then return i * SIM_DT end
        if m2 > prevM2 then passedClosest = true end
        if passedClosest and i > 3 and (sx * svx + sy * svy + sz * svz) > 0 then
            return nil
        end
                prevM2 = m2
    end
    return nil
end

-- Straight-line closest approach of the ball path to the player. Filters out
-- balls that would only graze the outer prediction radius without hitting.
local function checkTrajectoryIntersection(bx, by, bz, bvx, bvy, bvz, px, py, pz)
    local vmag2 = bvx * bvx + bvy * bvy + bvz * bvz
    if vmag2 < 1e-3 then return false end
    local dx, dy, dz = px - bx, py - by, pz - bz
    local t = (dx * bvx + dy * bvy + dz * bvz) / vmag2
    if t < 0 then return false end
    local cx, cy, cz = bx + bvx * t, by + bvy * t, bz + bvz * t
    local cdist2 = (px - cx) * (px - cx) + (py - cy) * (py - cy) + (pz - cz) * (pz - cz)
    local limit = CPA_TOLERANCE
    if vmag2 > 25000 then
        local factor = math.clamp(25000 / vmag2, 0.35, 1.0)
        limit = limit * factor
    end
    return cdist2 <= limit * limit
end

--==== Parry input state ====--
local lastParryAt = -math.huge
local lastDeflectAt = -math.huge
local deflectTimes = {}

local function isDeflecting()
    local value = LocalPlayer:GetAttribute("isDeflecting")
    return value == true or value == "true" or value == 1
end

local function recentDeflects(now)
    local count = 0
    for _, t in ipairs(deflectTimes) do
        if now - t < CLASH_RECENT_WINDOW then count = count + 1 end
    end
    return count
end

-- Record when our own deflect starts. The clash logic uses this window to
-- react faster during close exchanges.
connect(LocalPlayer:GetAttributeChangedSignal("isDeflecting"), function()
    if isDeflecting() then
        local now = os.clock()
        lastDeflectAt = now
        deflectTimes[#deflectTimes + 1] = now
        while #deflectTimes > 8 do table.remove(deflectTimes, 1) end
    end
end)

local function refreshCameraMute()
    if cameraMuted and os.clock() >= cameraMuteUntil then
        restoreCameraInput()
    end
end

--==== Ball fallback sampling (used when the ball module hook is not ready) ====--
local nextBallScan = 0

local function scanFallbackBalls(now)
    if now < nextBallScan then return end
    nextBallScan = now + 0.5
    for _, child in ipairs(workspace:GetChildren()) do
        if child:IsA("BasePart") and child.Name == BALL_NAME then
            getEntry(child)
        end
    end
end

local function sampleFallbackBalls(now)
    for body, entry in pairs(entries) do
        if not body.Parent then
            entries[body] = nil
        elseif now - entry.HookTime > 0.25 then
            local ok, pos = pcall(function() return body.Position end)
            if ok and isFiniteVector(pos) then
                sampleFallbackEntry(entry, now, pos)
                entry.TargetKnown = false
            end
        end
    end
end

do
--==== Ability Detection / Guard (ported from basicAP.lua) ====--
-- Defensive abilities (anything whose module mentions "deflect"/"dodge")
-- are tracked through the game's Actions.ABILITY_COOLDOWN signal. While an
-- auto-deflect is up, the guard skips firing so a parry is not wasted.
-- Nothing is loaded or scanned until the toggle is switched on.
local abilityDefensive = {}
local abilityActive = {}
local abilityGuardState = { ready = false, pending = false, nextTry = 0 }
-- Cache the per-module scan across reloads so the heavy decompile pass only
-- runs once per session when possible.
local abilityCache = rawget(_G, "__AutoParryScratchV2_AbilityCache")
if type(abilityCache) ~= "table" then
    abilityCache = {}
    rawset(_G, "__AutoParryScratchV2_AbilityCache", abilityCache)
end

local function abilityGuardIsActive()
    if not (Config.AbilityGuard or Config.SmartParry) then return false end
    for _ in pairs(abilityActive) do
        return true
    end
    return false
end

local function initAbilityGuard(now)
    local state = abilityGuardState
    if state.ready or state.pending then return end
    if now < state.nextTry then return end
    state.nextTry = now + 2
    state.pending = true
    task.spawn(function()
        RuntimeLog.Log("ABILITY", "initAbilityGuard scan BEGIN")
        local ok = pcall(function()
            local actionsMod = ReplicatedStorage:FindFirstChild("Actions")
            local dataBins = ReplicatedStorage:FindFirstChild("DataBins")
            local abilityDataMod = dataBins and dataBins:FindFirstChild("AbilityData")
            local modules = ReplicatedStorage:FindFirstChild("AbilityModules")
            if not (actionsMod and abilityDataMod and modules) then
                RuntimeLog.Log("ABILITY", "game modules missing; scan skipped")
                return
            end

            RuntimeLog.Log("ABILITY", "require Actions BEGIN")
            local actionsOK, actions = pcall(require, actionsMod)
            RuntimeLog.Log("ABILITY", "require Actions END ok=" .. tostring(actionsOK))
            if not actionsOK or type(actions) ~= "table" then return end
            local signal = actions.ABILITY_COOLDOWN
            if not signal then
                RuntimeLog.Log("ABILITY", "ABILITY_COOLDOWN signal missing")
                return
            end

            RuntimeLog.Log("ABILITY", "require AbilityData BEGIN")
            local dataOK, abilityData = pcall(require, abilityDataMod)
            RuntimeLog.Log("ABILITY", "require AbilityData END ok=" .. tostring(dataOK))
            if not dataOK or type(abilityData) ~= "table" then abilityData = {} end

            local childrenOK, moduleList = pcall(function() return modules:GetChildren() end)
            RuntimeLog.Log("ABILITY", "module list ok=" .. tostring(childrenOK)
                .. " count=" .. tostring(childrenOK and type(moduleList) == "table" and #moduleList or "?"))
            if childrenOK and type(moduleList) == "table" then
                for index, module in ipairs(moduleList) do
                    if module:IsA("ModuleScript") and module.Name:sub(1, 1) ~= "_" then
                        local marked = abilityCache[module.Name]
                        if marked == nil then
                            marked = false
                            if type(decompile) == "function" then
                                RuntimeLog.Log("ABILITY", "scan " .. tostring(index) .. "/"
                                    .. tostring(#moduleList) .. " decompile " .. tostring(module.Name) .. " BEGIN")
                                local srcOK, src = pcall(decompile, module)
                                RuntimeLog.Log("ABILITY", "decompile " .. tostring(module.Name)
                                    .. " END ok=" .. tostring(srcOK))
                                if srcOK and type(src) == "string" then
                                    local lower = src:lower()
                                    marked = string.find(lower, "deflect", 1, true) ~= nil
                                        or string.find(lower, "dodge", 1, true) ~= nil
                                end
                            end
                            if not marked then
                                local lowerName = module.Name:lower()
                                marked = string.find(lowerName, "deflect", 1, true) ~= nil
                                    or string.find(lowerName, "dodge", 1, true) ~= nil
                            end
                            abilityCache[module.Name] = marked
                        end
                        if marked then abilityDefensive[module.Name] = true end
                    end
                end
            end

            local function activeTime(name)
                local data = abilityData[name]
                if type(data) ~= "table" then return 0 end
                local t = data.ActiveTime or data.Duration or 0
                return type(t) == "number" and math.max(t, 0) or 0
            end

            -- Ability Guard only blocks parry while an auto-deflect is really
            -- up. The game shows that as the local player's "isDeflecting"
            -- attribute. A full ability ActiveTime can be much longer than
            -- the deflect (Zap Deflect has ActiveTime 4 s but its deflect
            -- lasts 0.7 s), so the old timer blocked parry for seconds after
            -- the deflect had already ended.
            local GUARD_WAIT_DEFLECT = 0.5 -- wait for the auto-deflect to start
            local GUARD_TAIL = 0.03 -- release right after the auto-deflect ends
            local GUARD_MAX_HOLD = 2.5 -- cap for normal abilities

            local conn = signal:Connect(function(name)
                if not (Config.AbilityGuard or Config.SmartParry)
                    or not abilityDefensive[name] then return end
                local token = {}
                abilityActive[name] = token
                local started = os.clock()
                local maxHold = math.max(GUARD_MAX_HOLD, activeTime(name))

                task.spawn(function()
                    local sawDeflect = false
                    local lastDeflectAt = 0
                    while running and abilityActive[name] == token do
                        local now = os.clock()
                        if now - started >= maxHold then break end
                        if isDeflecting() then
                            sawDeflect = true
                            lastDeflectAt = now
                        elseif sawDeflect then
                            -- Auto-deflect ended: release after a short tail.
                            if now - lastDeflectAt >= GUARD_TAIL then break end
                        elseif now - started >= GUARD_WAIT_DEFLECT then
                            -- No auto-deflect started for this ability.
                            break
                        end
                        RunService.Heartbeat:Wait()
                    end
                    if abilityActive[name] == token then
                        abilityActive[name] = nil
                    end
                end)
            end)
            connections[#connections + 1] = conn
            state.ready = true
        end)
        state.pending = false
        RuntimeLog.Log("ABILITY", "initAbilityGuard scan END ok=" .. tostring(ok)
            .. " ready=" .. tostring(state.ready))
        if not ok then
            state.nextTry = os.clock() + 2
        end
    end)
end

local function abilityGuardStep(now)
    if not (Config.AbilityGuard or Config.SmartParry) then return end
    if not abilityGuardState.ready then
        initAbilityGuard(now)
    end
end

connect(LocalPlayer.CharacterAdded, function()
    for name in pairs(abilityActive) do
        abilityActive[name] = nil
    end
end)

extraHooks.abilityGuardIsActive = abilityGuardIsActive
extraHooks.abilityGuardStep = abilityGuardStep
end

--==== Decision: find the incoming targeted ball ====--
local lastDecide = -1e9
local gBest = nil
local gPlayerX, gPlayerY, gPlayerZ = 0, 0, 0
local lastCharacter = nil

local function resetThreat(entry)
    entry.HitTime = math.huge
    entry.Radius = 0
    entry.Dist = math.huge
    entry.Radial = 0
    entry.Approaching = false
    entry.Confirmed = false
    entry.CloseFlag = false
    entry.Contact = false
    entry.ClashUntil = nil
end

local function entryTargetsMe(entry, highlighted)
    if entry.TargetKnown then return entry.TargetsMe end
    return highlighted
end

-- Cached distance to the nearest living other player. Used by the clash
-- catch / extreme clash so it only runs for close exchanges.
local nearestPlayerCacheAt = -1
local nearestPlayerCacheDist = math.huge
local function nearestOtherPlayerDistance(pos)
    local t = os.clock()
    if t - nearestPlayerCacheAt < 0.25 then return nearestPlayerCacheDist end
    nearestPlayerCacheAt = t
    local best = math.huge
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local chr = plr.Character
            local hum = chr and chr:FindFirstChildWhichIsA("Humanoid")
            local root = chr and (chr:FindFirstChild("HumanoidRootPart") or chr.PrimaryPart)
            if hum and hum.Health > 0 and root then
                local d = (root.Position - pos).Magnitude
                if d < best then best = d end
            end
        end
    end
    nearestPlayerCacheDist = best
    return best
end

local function decideStep(now)
    local character = LocalPlayer.Character
    if character ~= lastCharacter then
        lastCharacter = character
        resetPlayerMotion()
    end
    local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
    local root = humanoid and humanoid.RootPart
    if not root then
        root = character and (character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart)
    end
    if not root or not root.Parent then
        gBest = nil
        return
    end

    if (humanoid and humanoid.Health <= 0) or character:FindFirstChild("FakeRoot") then
        gBest = nil
        return
    end

    local ppos = root.Position
    if not isFiniteVector(ppos) then
        gBest = nil
        return
    end
    local pvel = root.AssemblyLinearVelocity
    if not isFiniteVector(pvel) then pvel = Vector3.zero end
    local pvx, pvy, pvz = pvel.X, pvel.Y, pvel.Z
    updatePlayerMotion(now, pvx, pvy, pvz)

    local paX, paY, paZ = 0, 0, 0
    local pm = playerMotion
    if pm.amag > 1e-6 then
        local k = 1
        if pm.amag > MAX_PLAYER_ACCEL then k = MAX_PLAYER_ACCEL / pm.amag end
        paX, paY, paZ = pm.ax * k, pm.ay * k, pm.az * k
    end
    local moving = pm.speed > MIN_MOVING_SPEED

    -- All range thresholds scale with the player's chosen parry distance so
    -- the slider actually controls how close the ball has to be.
    local baseR = extraHooks.effectiveParryDistance()
    local maxCap = math.max(baseR, MAX_HIT_RADIUS)
    local contactR = baseR * CONTACT_MULT
    local faceR = baseR * FACE_FACTOR
    local closeR = baseR * CLOSE_RATIO
    local clashR = baseR * CLASH_RATIO
    local highlighted = isTargeted()

    local best, bestTime = nil, math.huge
    local clashBest, clashBestTti = nil, math.huge

    for body, entry in pairs(entries) do
        if entry.Phasing then
            resetThreat(entry)
        elseif entry.Pos and body.Parent then
            local bp = entry.Pos
            local bx, by, bz = bp.X, bp.Y, bp.Z
            entry.bpx, entry.bpy, entry.bpz = bx, by, bz
            local dx = bx - ppos.X
            local dy = by - ppos.Y
            local dz = bz - ppos.Z
            local dist0 = math.sqrt(dx * dx + dy * dy + dz * dz)
            local bvel = entry.Vel
            local bacc = entry.Acc
            local bvx, bvy, bvz = bvel.X, bvel.Y, bvel.Z
            local bvMag = bvel.Magnitude
            local rvx = bvx - pvx
            local rvy = bvy - pvy
            local rvz = bvz - pvz
            local vMag = math.sqrt(rvx * rvx + rvy * rvy + rvz * rvz)

            if entryTargetsMe(entry, highlighted) and bvMag > 0.1 then
                local invDist = dist0 > 0.01 and (1 / dist0) or 0
                local radialNow = 0
                if invDist > 0 then
                    radialNow = -(dx * invDist * rvx + dy * invDist * rvy + dz * invDist * rvz)
                end
                if dist0 <= faceR and radialNow > 0 then
                    entry.HitTime = 0
                    entry.Radius = baseR
                    entry.Dist = dist0
                    entry.Radial = 1
                    entry.Approaching = true
                    entry.Confirmed = true
                    entry.CloseFlag = true
                    entry.Contact = true
                    if bestTime > 0 then
                        best, bestTime = entry, 0
                    end
                elseif vMag > 0.1 and dist0 > 0.01 then
                    local radial = radialNow
                    entry.Dist = dist0
                    entry.Radial = radial
                    entry.Contact = dist0 <= contactR

                    if radial > -vMag * 0.1736 then
                        local cap = maxCap
                        if vMag > 5000 then
                            cap = cap * math.clamp(5000 / vMag, 0.4, 1)
                        end
                        local radius = math.clamp(
                            baseR + vMag * (LATENCY_LEAD + extraHooks.adaptiveLeadBonus()), baseR, cap)
                        if moving then radius = radius * MOVING_RADIUS_BOOST end
                        local baccMag = bacc.Magnitude
                        if baccMag > CURVE_THRESHOLD then
                            local cf = math.min(baccMag / CURVE_THRESHOLD, 4)
                            radius = math.min(radius * (CURVE_RADIUS_BOOST ^ (cf * 0.5)), cap)
                        end
                        local ht = predictHitTime(dx, dy, dz, rvx, rvy, rvz,
                            bacc.X, bacc.Y, bacc.Z,
                            radius, paX, paY, paZ)
                        entry.HitTime = ht or math.huge
                        entry.Radius = radius
                        entry.Approaching = radial > 0.01
                        entry.Confirmed = ht ~= nil and checkTrajectoryIntersection(
                            bx, by, bz, bvx, bvy, bvz,
                            ppos.X, ppos.Y, ppos.Z)
                        entry.CloseFlag = (dist0 <= closeR and radial > 0.01) or dist0 <= clashR

                        if ht and ht < bestTime and entry.Confirmed and entry.Approaching then
                            best, bestTime = entry, ht
                        end
                    else
                        resetThreat(entry)
                        entry.Dist = dist0
                        entry.Radial = radial
                        entry.Contact = dist0 <= contactR
                    end
                else
                    resetThreat(entry)
                    entry.Dist = dist0
                    entry.Contact = dist0 <= contactR
                end
            else
                resetThreat(entry)
                entry.Dist = dist0
                entry.Contact = dist0 <= contactR
                -- Close rebound catch only: right after our own deflect the
                -- ball can come straight back before its target flag flips to
                -- us. Accept it only when it is close, fast, incoming and on
                -- a path that truly hits us. A nearby ball that is not coming
                -- at us never becomes a threat here.
                local opponentNear = nearestOtherPlayerDistance(ppos)
                local recentDeflect = lastDeflectAt > -1e8
                    and now - lastDeflectAt < CLASH_POST_DEFLECT
                if recentDeflect and dist0 > 0.01
                    and dist0 <= clashR + CLASH_URGENT_RANGE
                    and not entry.Phasing and opponentNear < CLASH_NEAREST_PLAYER
                    and (entry.LastTrackAt or 0) > 0
                    and now - entry.LastTrackAt < 0.1 then
                    local inv = 1 / dist0
                    local closing = -(dx * inv * rvx + dy * inv * rvy + dz * inv * rvz)
                    if closing > CLASH_CATCH_MIN_CLOSING then
                        local incomingTti = dist0 / closing
                        if incomingTti <= CLASH_CATCH_MAX_TTI
                            and checkTrajectoryIntersection(
                                bx, by, bz, bvx, bvy, bvz,
                                ppos.X, ppos.Y, ppos.Z) then
                            entry.HitTime = incomingTti
                            entry.Radius = clashR
                            entry.Radial = closing
                            entry.Approaching = true
                            entry.Contact = dist0 <= contactR
                            entry.Confirmed = true
                            entry.CloseFlag = true
                            entry.ClashUntil = now + CLASH_HOLD
                            clashBest, clashBestTti = entry, incomingTti
                        end
                    end
                end
            end
        else
            resetThreat(entry)
        end
    end

    if clashBest and (not best or clashBestTti < bestTime) then
        best, bestTime = clashBest, clashBestTti
    end

    -- Clash bookkeeping (from basicAP): a ball that is best and approaching
    -- while already inside the clash radius gets a ClashUntil hold window.
    if best and best.Approaching then
        if best.Dist ~= nil and best.Dist <= clashR then
            best.ClashUntil = now + CLASH_HOLD
        end
    end

    gPlayerX, gPlayerY, gPlayerZ = ppos.X, ppos.Y, ppos.Z
    gBest = best
    lastDecide = now
end

local function tryFire(now, best, atFace, fast)
    -- Hard local floor: 0.2s normally, 0.1s only in a real close clash.
    local floor = fast and CLASH_REFIRE or REFIRE_FLOOR
    if now - lastParryAt < floor then return false end
    -- If the game exposes the parry button's cooldown and it is still
    -- active, wait unless the ball is literally in our face (where a late
    -- parry would otherwise be missed completely).
    if gameOnCooldown() and not atFace then return false end
    parryClick(true)
    lastParryAt = now
    best.LastFire = now
    return true
end

-- Firing, ported from autoparry.lua's fireStep. Clash logic:
--   * Close-range balls (Radial > 0 and distance <= CloseRangeThreshold)
--     fire immediately.
--   * A ball inside the clash radius while its clash window is still open
--     (ClashUntil in the future) is treated as a threat.
local function fireReference(now, best, baseR, contactR, faceR, closeR, clashR)
    local age = now - lastDecide
    local dist
    if age > 0 then
        local halfAgeSq = 0.5 * age * age
        local bx = best.bpx + best.Vel.X * age + best.Acc.X * halfAgeSq
        local by = best.bpy + best.Vel.Y * age + best.Acc.Y * halfAgeSq
        local bz = best.bpz + best.Vel.Z * age + best.Acc.Z * halfAgeSq
        local mvx = playerMotion.vx + playerMotion.ax * age
        local mvy = playerMotion.vy + playerMotion.ay * age
        local mvz = playerMotion.vz + playerMotion.az * age
        local dx = bx - (gPlayerX + mvx * age)
        local dy = by - (gPlayerY + mvy * age)
        local dz = bz - (gPlayerZ + mvz * age)
        dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    else
        dist = best.Dist
    end
    local atFace = dist <= faceR
    local contact = dist <= contactR or best.Contact
    local atContact = best.Contact

    -- Close-clash support only: the ball must be on us, incoming, and an
    -- opponent must be close. Everything else uses the precise normal path.
    local speed = best.Vel.Magnitude
    local recentDeflect = now - lastDeflectAt < CLASH_POST_DEFLECT
    local holdOpen = best.ClashUntil ~= nil and now < best.ClashUntil
    local here = Vector3.new(gPlayerX, gPlayerY, gPlayerZ)
    local opponentDist = nearestOtherPlayerDistance(here)
    local opponentClose = opponentDist < CLASH_NEAREST_PLAYER
    local fastClash = opponentClose
        and dist <= clashR
        and best.Approaching == true
        and (speed >= CLASH_FAST_SPEED or recentDeflect)
        and (best.Contact == true or best.Confirmed == true or best.Radial > 0)

    -- autoparry.lua: a targeted ball already inside the close-range
    -- threshold with Radial > 0 fires immediately (when input is ready).
    if best.Radial and best.Radial > 0 and best.Dist ~= nil
        and best.Dist <= Config.CloseRangeThreshold then
        if inputReady() or atContact then
            if tryFire(now, best, atContact, fastClash) then
                best.LastFire = now
                best.ClashUntil = now + CLASH_HOLD
            end
        end
        return
    end

    local threat = false
    if dist <= faceR or best.Contact or dist <= clashR then
        threat = true
    end
    if not threat and contact then threat = true end
    if not threat and best.Approaching then
        local effR = contact and contactR or best.Radius
        if best.HitTime <= age + CATCH_MARGIN + SIM_DT + extraHooks.adaptiveLeadBonus()
            or dist <= effR then
            if best.Confirmed then threat = true end
        end
    end
    -- Old ClashSpam tolerance, kept narrow: only an approaching ball inside
    -- clash range, or the short hold window after a real close deflect.
    local clashWin = dist <= clashR + CLASH_URGENT_RANGE
    local urgent = holdOpen and clashWin
    if best.Approaching and dist <= clashR + CLASH_FAST_RANGE then
        threat = true
    end
    if urgent then threat = true end
    if not threat then return end

    if not inputReady() and not atContact then
        return
    end

    if tryFire(now, best, atFace, fastClash) then
        best.LastFire = now
    end
end

local function fireStep(now)
    local best = gBest
    if not best or not Config.AutoParry then return end
    if not best.Body or not best.Body.Parent then return end

    local baseR = extraHooks.effectiveParryDistance()
    local contactR = baseR * CONTACT_MULT
    local faceR = baseR * FACE_FACTOR
    local closeR = baseR * CLOSE_RATIO
    local clashR = baseR * CLASH_RATIO

    -- The Ability Guard skips a parry while an auto-deflect is up, but it is
    -- ignored during a clash (hold window, recent deflects with the ball close,
    -- contact, or the ball inside the clash radius). The parry still waits
    -- while the auto-deflect itself is active.
    if extraHooks.abilityGuardIsActive and extraHooks.abilityGuardIsActive() then
        local inClash = (best.ClashUntil ~= nil and now < best.ClashUntil)
            or (now - lastDeflectAt < CLASH_POST_DEFLECT
                and recentDeflects(now) >= CLASH_RECENT_COUNT)
            or best.Contact == true
            or (best.Dist ~= nil and best.Dist <= clashR)
        if not inClash or isDeflecting() then return end
    end

    fireReference(now, best, baseR, contactR, faceR, closeR, clashR)
end

do
--==== Occlusion Check (ported from basicAP.lua) ====--
-- Raycasts from the ball toward the player and skips firing when solid world
-- geometry blocks the path. Humanoid characters are treated as non-solid.
local occRayParams = RaycastParams.new()
occRayParams.FilterType = Enum.RaycastFilterType.Exclude
occRayParams.IgnoreWater = true
local occIgnore = {}

local function occlusionBlocked(entry, nearRange)
    if not entry then return false end
    -- Inside the configured Parry Distance the ball is close enough that the
    -- distance slider wins: fire even if world geometry clips the ray. The
    -- ray then only suppresses speculative long-range parries through walls.
    if nearRange and entry.Dist and entry.Dist <= nearRange then return false end
    local character = LocalPlayer.Character
    if not character then return false end
    if type(entry.bpx) ~= "number" or type(entry.bpy) ~= "number" or type(entry.bpz) ~= "number" then
        return false
    end
    local origin = Vector3.new(entry.bpx, entry.bpy, entry.bpz)
    local target = Vector3.new(gPlayerX, gPlayerY, gPlayerZ)
    local dir = target - origin
    if dir.Magnitude < 0.5 then return false end
    table.clear(occIgnore)
    occIgnore[1] = character
    if entry.Body then occIgnore[2] = entry.Body end
    for _ = 1, 4 do
        occRayParams.FilterDescendantsInstances = occIgnore
        local res = workspace:Raycast(origin, dir, occRayParams)
        if not res then return false end
        local inst = res.Instance
        local solid = inst.CanCollide
        if solid then
            local model = inst:FindFirstAncestorOfClass("Model")
            if model and model:FindFirstChildOfClass("Humanoid") then
                solid = false
            end
        end
        if solid then return true end
        occIgnore[#occIgnore + 1] = inst
        origin = res.Position + dir.Unit * 0.05
        dir = target - origin
        if dir.Magnitude < 0.5 then return false end
    end
    return false
end
extraHooks.occlusionBlocked = occlusionBlocked

end

do
--==== Clash Breaker + Auto Ability (ported from stizzyAP.lua) ====--
local skillState = {
    lastSkill = -math.huge,
    lastMyDeflect = -math.huge,
    wasDeflecting = false,
    order = {},
    idx = 0,
    deflects = {},
    nextNearest = 0,
    nearest = math.huge,
}
local SKILL_KEYCODES = {
    Enum.KeyCode.One,
    Enum.KeyCode.Two,
    Enum.KeyCode.Three,
    Enum.KeyCode.Four,
}

local function sendSkillPress(slot)
    local keyCode = SKILL_KEYCODES[slot]
    task.spawn(function()
        if type(keypress) == "function" and type(keyrelease) == "function" then
            local ok = pcall(function()
                local code = 0x30 + slot
                keypress(code)
                RunService.RenderStepped:Wait()
                RunService.RenderStepped:Wait()
                keyrelease(code)
            end)
            if ok then return end
        end
        if keyCode then
            pcall(function()
                VirtualInputManager:SendKeyEvent(true, keyCode, false)
            end)
            RunService.RenderStepped:Wait()
            RunService.RenderStepped:Wait()
            pcall(function()
                VirtualInputManager:SendKeyEvent(false, keyCode, false)
            end)
        end
    end)
end

-- Auto Ability / Clash Breaker slot readiness comes straight from the game's
-- own Inputs table. A slot is only chosen when it has a resolved ability,
-- is unlocked (input lock clear), and is not blocked by cooldown/faceoff/target.
local abilityInputs = nil
local abilityInputsNextTry = 0

local function resolveAbilityInputs(now)
    if abilityInputs then return abilityInputs end
    if now < abilityInputsNextTry then return nil end
    abilityInputsNextTry = now + 2
    local ok, inputs = pcall(function()
        local replicatedFirst = game:GetService("ReplicatedFirst")
        local core = replicatedFirst:FindFirstChild("Core")
        local module = core and core:FindFirstChild("Inputs")
        if not module then return nil end
        return require(module)
    end)
    if ok and type(inputs) == "table" then
        abilityInputs = inputs
        return inputs
    end
    return nil
end

local function tableField(tbl, key)
    if type(tbl) ~= "table" then return nil end
    local ok, value = pcall(rawget, tbl, key)
    if ok then return value end
    return nil
end

local function abilitySlotReady(slot, now)
    local inputs = resolveAbilityInputs(now or os.clock())
    if not inputs then return false end
    local entry = tableField(inputs, "Ability" .. tostring(slot))
    if type(entry) ~= "table" then return false end

    local input = tableField(entry, "Input")
    if type(input) ~= "table" or tableField(input, "Enabled") == false then
        return false
    end
    local inputLock = tableField(input, "Lock")
    if type(inputLock) ~= "table" or tableField(inputLock, "Locked") ~= false then
        return false
    end

    local button = tableField(entry, "Button")
    if type(button) ~= "table" then return false end
    if tableField(button, "HasResolved") ~= true then return false end
    local abilityName = tableField(button, "AbilityName")
    if type(abilityName) ~= "string" or abilityName == "" then return false end
    if tableField(button, "FaceOffDisabled") == true then return false end
    if tableField(button, "NoTargetDisabled") == true then return false end
    if tableField(button, "IsOnCooldown") == true
        and tableField(button, "CooldownBlocksUse") ~= false then
        return false
    end
    return true
end

local function useSkill(why)
    if not Config.AutoParry then return false end
    local now = os.clock()
    local pool = {}
    for i = 1, 4 do
        if abilitySlotReady(i, now) then pool[#pool + 1] = i end
    end
    if #pool == 0 then return false end

    local state = skillState
    local order = state.order
    local valid = #order == #pool and state.idx < #order
    if valid then
        for _, slot in ipairs(pool) do
            if not table.find(order, slot) then
                valid = false
                break
            end
        end
    end
    if not valid then
        order = {}
        for i, slot in ipairs(pool) do order[i] = slot end
        for i = #order, 2, -1 do
            local j = math.random(i)
            order[i], order[j] = order[j], order[i]
        end
        state.order = order
        state.idx = 0
    end
    state.idx = state.idx + 1
    local slot = order[state.idx]
    if not abilitySlotReady(slot, now) then return false end
    state.lastSkill = now
    sendSkillPress(slot)
    return true
end

local function skillCharacterRoot(chr)
    if not chr then return nil end
    local hum = chr:FindFirstChildWhichIsA("Humanoid")
    if hum and hum.RootPart then return hum.RootPart end
    return chr:FindFirstChild("HumanoidRootPart") or chr.PrimaryPart
end

local function skillStep(now)
    if not Config.AutoParry then return end
    local smart = Config.SmartParry
    if not (Config.ClashBreaker or Config.AutoAbility or smart) then
        skillState.wasDeflecting = false
        return
    end

    local def = isDeflecting()
    if def and not skillState.wasDeflecting then
        skillState.lastMyDeflect = now
        local deflects = skillState.deflects
        deflects[#deflects + 1] = now
        if #deflects > 6 then table.remove(deflects, 1) end
    end
    skillState.wasDeflecting = def

    local best = gBest
    local root = skillCharacterRoot(LocalPlayer.Character)
    if not (best and root and root.Parent) then return end

    -- The nearest-player scan is only needed by Clash Breaker, and it is
    -- throttled to ~8 Hz instead of running every frame.
    local nearest = math.huge
    if Config.ClashBreaker or smart then
        if now >= skillState.nextNearest then
            skillState.nextNearest = now + 0.12
            local found = math.huge
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer then
                    local chr = plr.Character
                    if chr then
                        local hum = chr:FindFirstChildWhichIsA("Humanoid")
                        local hrp = skillCharacterRoot(chr)
                        if hum and hum.Health > 0 and hrp then
                            local dist = (hrp.Position - root.Position).Magnitude
                            if dist < found then found = dist end
                        end
                    end
                end
            end
            skillState.nearest = found
        end
        nearest = skillState.nearest or math.huge
    end

    local recent = 0
    for _, t in ipairs(skillState.deflects) do
        if now - t < 2.5 then recent = recent + 1 end
    end
    local inClash = now - skillState.lastMyDeflect < 2.5 and nearest < 40
    local d = best.Dist or math.huge

    if (Config.ClashBreaker or smart) and inClash and nearest < 20 and recent >= 2
        and d < 25 and now - skillState.lastSkill > 1.2 then
        pcall(useSkill, "clash breaker")
    end

    if (Config.AutoAbility or smart) and best.Confirmed and best.Approaching
        and d > 20 and now - skillState.lastSkill > 3 then
        local hitIn = best.HitTime or math.huge
        local blockTime = liveTimings.DeflectBlockTime
        local lockedAtImpact = gameOnCooldown()
            and hitIn < math.min(0.3, blockTime * 0.5)
        local unregistered = lastParryAt > -math.huge
            and lastParryAt > skillState.lastMyDeflect
            and now - lastParryAt > math.min(0.2, blockTime * 0.5)
            and now - lastParryAt < math.max(0.2, blockTime - 0.1)
            and not def
        local canSave = (lockedAtImpact and hitIn < 0.3)
            or (unregistered and (hitIn < 0.15 or d < 8))
        if canSave then
            pcall(useSkill, "auto ability")
        end
    end
end

extraHooks.skillStep = skillStep
extraHooks.resetSkill = function()
    skillState.lastSkill = -math.huge
    skillState.lastMyDeflect = -math.huge
    skillState.wasDeflecting = false
    skillState.idx = 0
    skillState.order = {}
    skillState.nextNearest = 0
    skillState.nearest = math.huge
    table.clear(skillState.deflects)
end
end

resetParryState = function()
    lastParryAt = -math.huge
    lastDeflectAt = -math.huge
    table.clear(deflectTimes)
    lastDecide = -1e9
    gBest = nil
    resetPlayerMotion()
    if extraHooks.resetSkill then extraHooks.resetSkill() end
    for _, entry in pairs(entries) do
        entry.LastFire = -math.huge
        entry.ClashUntil = nil
        entry.HitTime = math.huge
        entry.Approaching = false
        entry.Confirmed = false
        entry.CloseFlag = false
        entry.Contact = false
    end
    if blatantRestore then pcall(blatantRestore) end
end

--==== Blatant (ride a moving ball that targets you) ====--
local blatant = {
    character = nil,
    root = nil,
    saved = nil,
    body = nil,
}
local BLANT_STALE_AFTER = 0.25

blatantRestore = function()
    local root = blatant.root
    local saved = blatant.saved
    if root and saved and root.Parent then
        pcall(function()
            root.CFrame = CFrame.new(saved.Position) * (root.CFrame - root.CFrame.Position)
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end)
    end
    blatant.character = nil
    blatant.root = nil
    blatant.saved = nil
    blatant.body = nil
end
blatantReset = blatantRestore

local function blatantSpeed(entry)
    local speed = entry.Vel.Magnitude
    local ok, vel = pcall(function()
        local body = entry.Body
        if body and body:IsA("BasePart") then return body.AssemblyLinearVelocity end
        return nil
    end)
    if ok and isFiniteVector(vel) then
        speed = math.max(speed, vel.Magnitude)
    end
    return speed
end

local function blatantUsable(entry, highlighted)
    if not entry or not entry.Body or not entry.Body.Parent then return nil end
    if not entryTargetsMe(entry, highlighted) then return nil end
    if entry.Phasing then return nil end
    if os.clock() - entry.LastTrackAt > BLANT_STALE_AFTER then return nil end
    if blatantSpeed(entry) < BLANT_MIN_SPEED then return nil end
    local pos = entry.Pos
    if not isFiniteVector(pos) then return nil end
    return pos
end

local function blatantStep()
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildWhichIsA("Humanoid")
    local root = humanoid and humanoid.RootPart
    if not root and character then
        root = character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
    end

    if blatant.character and character ~= blatant.character then
        blatantRestore()
    end

    if not Config.Blatant or not root or not root.Parent then
        if blatant.saved then blatantRestore() end
        return
    end

    if humanoid and humanoid.Health <= 0 then
        blatantRestore()
        return
    end

    local highlighted = isTargeted()
    local entry, position
    if blatant.body then
        entry = entries[blatant.body]
        position = blatantUsable(entry, highlighted)
        if not position then entry = nil end
    end

    if not entry then
        blatant.body = nil
        local rootPos = root.Position
        local bestDistance = math.huge
        for _, candidate in pairs(entries) do
            local candidatePos = blatantUsable(candidate, highlighted)
            if candidatePos then
                local distance = (candidatePos - rootPos).Magnitude
                if distance < bestDistance then
                    bestDistance = distance
                    entry, position = candidate, candidatePos
                end
            end
        end
    end

    if not entry or not position then
        if blatant.saved then blatantRestore() end
        return
    end
    blatant.body = entry.Body

    if not blatant.saved then
        blatant.character = character
        blatant.root = root
        blatant.saved = root.CFrame
    elseif blatant.root ~= root then
        blatant.root = root
    end

    pcall(function()
        root.CFrame = CFrame.new(position) * (root.CFrame - root.CFrame.Position)
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
    end)
end

Loader.Step(88, "Initializing utility engines...")

--==== Shared helpers for the utility features ====
local function getHRP(chr)
    if not chr then return nil end
    local hum = chr:FindFirstChildWhichIsA("Humanoid")
    if hum and hum.RootPart then return hum.RootPart end
    local root = chr:FindFirstChild("HumanoidRootPart")
    if root then return root end
    return chr.PrimaryPart
end

extraHooks.localBodyCache = { character = nil, root = nil, humanoid = nil }

local function localRoot()
    local cache = extraHooks.localBodyCache
    local character = LocalPlayer.Character
    if not character then
        cache.character, cache.root, cache.humanoid = nil, nil, nil
        return nil
    end
    if cache.character == character then
        local hum = cache.humanoid
        if hum and hum.Parent then
            local root = cache.root
            if root and root.Parent then return root end
            root = hum.RootPart or character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
            cache.root = root
            return root
        end
    end
    local hum = character:FindFirstChildWhichIsA("Humanoid")
    local root = hum and hum.RootPart or character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
    cache.character = character
    cache.humanoid = hum
    cache.root = root
    return root
end

local function isAlive()
    localRoot()
    local cache = extraHooks.localBodyCache
    if not cache.character then return false end
    local hum = cache.humanoid
    if hum and hum.Health <= 0 then return false end
    return true
end

--==== Auto Ready (ported from autoparry.lua) ====
-- Repositions the character to Config.ReadyPosition during the intermission
-- frame (the game shows an IntermissionFrame while the match is being set up).
local readyFrame = nil
local readyAt = -math.huge

local function resolveIntermissionFrame()
    local ok, f = pcall(function()
        local gui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        local hud = gui and gui:FindFirstChild("HUD")
        local holder = hud and hud:FindFirstChild("HolderBottom")
        return holder and holder:FindFirstChild("IntermissionFrame")
    end)
    return (ok and f) or nil
end

local function refreshReadyFrame()
    local f = readyFrame
    if f then
        local p = f.Parent
        while p and p ~= LocalPlayer do p = p.Parent end
        if p == LocalPlayer then return f end
    end
    readyFrame = resolveIntermissionFrame()
    return readyFrame
end

readyFrame = refreshReadyFrame()

connect(LocalPlayer.DescendantAdded, function(inst)
    if inst:IsA("GuiObject") and inst.Name == "IntermissionFrame" then
        refreshReadyFrame()
    end
end)

connect(LocalPlayer.DescendantRemoving, function(inst)
    if inst == readyFrame then readyFrame = nil end
end)

local function saneReadyPos(pos)
    if typeof(pos) ~= "Vector3" then return false end
    if pos.X ~= pos.X or pos.Y ~= pos.Y or pos.Z ~= pos.Z then return false end
    if math.abs(pos.X) > Config.AutoReadyClamp or math.abs(pos.Y) > Config.AutoReadyClamp or math.abs(pos.Z) > Config.AutoReadyClamp then return false end
    return true
end

local function readyStep()
    local f = refreshReadyFrame()
    if not (f and f.Visible) then return end
    if not isAlive() then return end
    local root = localRoot()
    if not (root and saneReadyPos(Config.ReadyPosition)) then return end
    local coords = Config.ReadyPosition
    local look = root.CFrame.LookVector
    local fx, fz = look.X, look.Z
    local fm = math.sqrt(fx * fx + fz * fz)
    if fm < 0.01 then
        fx, fz, fm = 0, 1, 1
    end
    pcall(function()
        root.CFrame = CFrame.lookAt(coords, coords + Vector3.new(fx / fm, 0, fz / fm))
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
    end)
end

connect(RunService.Heartbeat, function()
    if not running or not Config.AutoReady then return end
    local now = os.clock()
    if now - readyAt < (Config.ReadyRate or 0.1) then return end
    readyAt = now
    readyStep()
end)

autoReadyRefresh = function() readyAt = -math.huge end

do
--==== Auto Walk (from autoparry.lua) ====--
-- Keeps the humanoid walking in the camera's forward direction while the
-- toggle is on. With Follow Ball enabled it instead walks constantly toward
-- the Death Ball's current position (horizontal X/Z plane).
local autoWalkMoving = false
local followBallPart = nil
local followBallNextScan = 0
local followBallWantMove = false

local function autoWalkHumanoid()
    local character = LocalPlayer.Character
    if not character then return nil end
    local cache = extraHooks.localBodyCache
    if cache.character ~= character then localRoot() end
    local hum = cache.humanoid
    if hum and hum.Health > 0 then return hum end
    return nil
end

local function isLikelyBallPart(part)
    if not part or part.Parent == nil or not part:IsA("BasePart") then return false end
    local character = LocalPlayer.Character
    if character and part:IsDescendantOf(character) then return false end
    local lower = string.lower(part.Name)
    if string.find(lower, "ball", 1, true) then return true end
    return part:FindFirstChildOfClass("Highlight") ~= nil
end

local function followBallScore(part, entry, now)
    local score = 0
    if entry then
        score = score + 5
        -- Direct hook state is the strongest sign that this is the real ball.
        if entry.HookTime and now - entry.HookTime <= 0.75 then score = score + 20 end
        if entry.TargetKnown then score = score + 2 end
        if entry.TargetsMe then score = score + 3 end
        if entry.Confirmed then score = score + 2 end
        if entry.Vel and entry.Vel.Magnitude > 1 then score = score + 3 end
    end
    if part:FindFirstChildOfClass("Highlight") then score = score + 10 end
    if part:FindFirstChildOfClass("Trail") then score = score + 4 end
    if part:FindFirstChild("DeflectParticles") then score = score + 3 end
    if part.Name == "Part" then score = score + 5 end
    local lower = string.lower(part.Name)
    if string.find(lower, "ball", 1, true) then score = score + 6 end
    if part.Parent == workspace then score = score + 2 end
    return score
end

local function findFollowBall(now)
    -- The ball render hook gives the exact ball part. Use it directly so the
    -- walk never targets a map prop that is also named "Part".
    local hookBody = hookShared.BallBody
    if hookBody and hookBody.Parent and hookBody:IsA("BasePart")
        and now - (hookShared.BallSeenAt or 0) <= 0.5 then
        followBallPart = hookBody
        return hookBody
    end
    -- Keep the current fallback target while it is still a ball part and
    -- rescan slowly, so the target cannot flip between parts every frame.
    if now < followBallNextScan then
        if isLikelyBallPart(followBallPart) then return followBallPart end
        return nil
    end
    followBallNextScan = now + 0.5
    local best, bestScore = nil, -1
    local character = LocalPlayer.Character
    for body, entry in pairs(entries) do
        if body.Parent and body:IsA("BasePart") and entry.Pos
            and now - entry.LastTrackAt <= 0.25
            and not (character and body:IsDescendantOf(character)) then
            local recentHook = entry.HookTime and now - entry.HookTime <= 0.5
            local hasLook = body:FindFirstChildOfClass("Highlight") ~= nil
            local moving = entry.Vel and entry.Vel.Magnitude > 1
            local lower = string.lower(body.Name)
            if recentHook or hasLook or moving
                or string.find(lower, "ball", 1, true) then
                local score = followBallScore(body, entry, now)
                if recentHook then score = score + 100 end
                if score > bestScore then
                    best, bestScore = body, score
                end
            end
        end
    end
    if not best then
        for _, child in ipairs(workspace:GetChildren()) do
            if isLikelyBallPart(child) then
                local score = followBallScore(child, entries[child], now)
                if score > bestScore then
                    best, bestScore = child, score
                end
            end
        end
    end
    followBallPart = best
    return best
end

local function autoWalkRelease()
    autoWalkMoving = false
    followBallWantMove = false
    local hum = autoWalkHumanoid()
    if hum then pcall(function() hum:Move(Vector3.zero, false) end) end
end

local function autoWalkStep()
    if not running then return end
    if not Config.AutoWalk then
        if autoWalkMoving then autoWalkRelease() end
        return
    end
    -- Auto Ready has priority. While the intermission frame is visible, do
    -- not walk or follow the ball at the same time.
    if Config.AutoReady then
        local f = refreshReadyFrame()
        if f and f.Visible then
            if autoWalkMoving then autoWalkRelease() end
            return
        end
    end
    local hum = autoWalkHumanoid()
    if not hum then
        if autoWalkMoving then autoWalkRelease() end
        return
    end
    if Config.FollowBall then
        local root = localRoot()
        local ball = findFollowBall(os.clock())
        if ball and root and root.Parent then
            local delta = ball.Position - root.Position
            local flat = Vector3.new(delta.X, 0, delta.Z)
            local dist = flat.Magnitude
            -- Hysteresis stops stop/go jitter right next to the ball.
            if followBallWantMove then
                if dist < 0.75 then followBallWantMove = false end
            elseif dist > 1.5 then
                followBallWantMove = true
            end
            if followBallWantMove and dist > 0.01 then
                hum:Move(flat.Unit, false)
                autoWalkMoving = true
            elseif autoWalkMoving then
                autoWalkRelease()
            end
        elseif autoWalkMoving then
            autoWalkRelease()
        end
        return
    end
    hum:Move(Vector3.new(0, 0, -1), true)
    autoWalkMoving = true
end

-- Run before render and again right before physics so the game's own controls
-- cannot clear the move direction before the character moves.
connect(RunService.RenderStepped, autoWalkStep)
connect(RunService.Stepped, autoWalkStep)
autoWalkReset = function()
    autoWalkRelease()
    followBallPart = nil
    followBallNextScan = 0
end

end

--==== Freeze (locks own position even in the air) ====
local freezeCF = nil

connect(RunService.RenderStepped, function()
    if not running or not Config.Freeze then return end
    local root = localRoot()
    if not (root and root.Parent) then return end
    if not freezeCF then freezeCF = root.CFrame end
    pcall(function()
        root.CFrame = freezeCF
    end)
end)

freezeReset = function()
    Config.Freeze = false
    freezeCF = nil
end

do
    --==== Phase (engine ported from dbTools' "phase") ====
    -- Three modes:
    --   walls  - only walls / vertical parts are crossed. Character parts stop
    --            colliding and the feet stay anchored at the floor height
    --            captured when Phase starts, so the floor still holds you.
    --   ground - only the ground and flat parts are crossed. Character parts
    --            keep colliding, so walls still block you. Flat parts under
    --            you get CanCollide=false while you pass through them.
    --   both   - everything is crossed: character parts stop colliding and
    --            there is no floor anchor.
    local phaseActive = false
    local phaseMode = nil
    local phaseLevel = nil
    local phaseCharacter = nil
    -- Remember each part's original CanCollide so turning Phase off never
    -- makes a part solid that was not solid before.
    local phaseSaved = {}
    local groundSaved = {}
    local groundKeep = {}
    local nextGroundScan = 0
    local groundOverlap = OverlapParams.new()
    groundOverlap.FilterType = Enum.RaycastFilterType.Exclude

    local function captureForPhase(character)
        for _, v in ipairs(character:GetDescendants()) do
            if v:IsA("BasePart") then
                if phaseSaved[v] == nil then
                    phaseSaved[v] = v.CanCollide
                end
                if v.CanCollide then
                    v.CanCollide = false
                end
            end
        end
    end

    local function phaseRestoreParts()
        for part, prev in pairs(phaseSaved) do
            if part.Parent then
                pcall(function() part.CanCollide = prev end)
            end
        end
        table.clear(phaseSaved)
    end

    local function phaseGroundRestore()
        for part, prev in pairs(groundSaved) do
            if part.Parent then
                pcall(function() part.CanCollide = prev end)
            end
        end
        table.clear(groundSaved)
        table.clear(groundKeep)
        nextGroundScan = 0
    end

    local function phaseRestore()
        phaseRestoreParts()
        phaseGroundRestore()
        phaseActive = false
        phaseMode = nil
        phaseLevel = nil
        phaseCharacter = nil
    end

    -- A flat / horizontal part (floor, platform, ramp, roof) has its up vector
    -- close to world up. Upright walls have a horizontal up vector.
    local function isFlatGround(part)
        if not part:IsA("BasePart") or not part.Anchored then return false end
        local ok, upVector = pcall(function() return part.CFrame.UpVector end)
        if not ok or typeof(upVector) ~= "Vector3" then return false end
        return math.abs(upVector.Y) >= 0.7
    end

    local function phaseGroundStep(root, velocity)
        local now = os.clock()
        if now < nextGroundScan then return end
        nextGroundScan = now + 0.06
        table.clear(groundKeep)

        local exclude = {}
        for _, plr in ipairs(Players:GetPlayers()) do
            local chr = plr.Character
            if chr then
                for _, d in ipairs(chr:GetDescendants()) do
                    if d:IsA("BasePart") then exclude[#exclude + 1] = d end
                end
            end
        end
        groundOverlap.FilterDescendantsInstances = exclude

        -- Look straight down under the player, with a little lead for speed.
        local vy = velocity and math.abs(velocity.Y) or 0
        local depth = math.clamp(6 + vy * 0.15, 6, 40)
        local center = root.Position + Vector3.new(0, -3 - depth * 0.5, 0)
        local ok, parts = pcall(function()
            return workspace:GetPartBoundsInBox(
                CFrame.new(center), Vector3.new(5, depth, 5), groundOverlap)
        end)
        if ok and type(parts) == "table" then
            for _, part in ipairs(parts) do
                if isFlatGround(part) then
                    groundKeep[part] = true
                    if groundSaved[part] == nil then
                        groundSaved[part] = part.CanCollide
                    end
                    if part.CanCollide then
                        pcall(function() part.CanCollide = false end)
                    end
                end
            end
        end

        -- Restore parts that are no longer under the player.
        for part, prev in pairs(groundSaved) do
            if not groundKeep[part] then
                if part.Parent then
                    pcall(function() part.CanCollide = prev end)
                end
                groundSaved[part] = nil
            end
        end
    end

    noclipReset = function()
        Config.Noclip = false
        phaseRestore()
    end

    connect(RunService.RenderStepped, function()
        if not running then return end
        if not Config.Noclip then
            if phaseActive or next(groundSaved) ~= nil then phaseRestore() end
            return
        end
        local mode = Config.PhaseMode or "walls"
        if phaseActive and phaseMode ~= mode then
            phaseRestore()
        end
        if not phaseActive then
            phaseActive = true
            phaseMode = mode
            phaseCharacter = LocalPlayer.Character
            local root = phaseCharacter and phaseCharacter:FindFirstChild("HumanoidRootPart")
            phaseLevel = (mode == "walls") and root and (root.Position.Y - 3) or nil
        end

        local character = LocalPlayer.Character
        if not character then return end
        local root = character:FindFirstChild("HumanoidRootPart")

        if mode == "ground" then
            -- Ground mode: the character stays solid so walls still block.
            if next(phaseSaved) ~= nil then phaseRestoreParts() end
            if root then
                phaseGroundStep(root, root.AssemblyLinearVelocity)
            end
            return
        end

        -- Walls and Both: character parts stop colliding.
        if next(groundSaved) ~= nil then phaseGroundRestore() end

        -- A late-loaded body or respawn gets a fresh floor anchor (walls only).
        if phaseCharacter ~= character then
            phaseRestoreParts()
            phaseCharacter = character
            if mode == "walls" then
                phaseLevel = root and (root.Position.Y - 3) or nil
            end
        end

        captureForPhase(character)

        if mode == "walls" and root and phaseLevel then
            local feetY = root.Position.Y - 3
            if feetY < phaseLevel then
                root.CFrame = root.CFrame * CFrame.new(0, phaseLevel - feetY, 0)
            end
        end
    end)

    --==== Walk Speed (logic ported from dbTools' speed row) ====
    -- Death Ball keeps resetting WalkSpeed, so the value is fought on two
    -- fronts: re-applied every Heartbeat AND forced back the instant the
    -- humanoid's WalkSpeed property changes. Steps of 5, clamped to 1..500,
    -- exactly like dbTools.
    local walkBoundHumanoid = nil
    local walkFightConns = {}

    local function walkHumanoid()
        local character = LocalPlayer.Character
        if not character then return nil end
        return character:FindFirstChildOfClass("Humanoid")
    end

    local walkInitHumanoid = walkHumanoid()
    local walkDefaultSpeed = walkInitHumanoid and walkInitHumanoid.WalkSpeed or 16

    local function walkForgetFights()
        for _, c in ipairs(walkFightConns) do
            pcall(function() c:Disconnect() end)
        end
        table.clear(walkFightConns)
        walkBoundHumanoid = nil
    end

    -- Connects the "WalkSpeed was reset" guard once per body and pushes the
    -- current Config.WalkSpeed straight away.
    local function walkFightResets(humanoid)
        if not humanoid then return end
        if walkBoundHumanoid == humanoid and #walkFightConns > 0 then
            if humanoid.WalkSpeed ~= Config.WalkSpeed then
                humanoid.WalkSpeed = Config.WalkSpeed
            end
            return
        end
        walkForgetFights()
        walkBoundHumanoid = humanoid
        walkFightConns[#walkFightConns + 1] = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
            if not running or not Config.WalkSpeedOn then return end
            if walkBoundHumanoid ~= humanoid then return end
            if humanoid.WalkSpeed ~= Config.WalkSpeed then
                humanoid.WalkSpeed = Config.WalkSpeed
            end
        end)
        if humanoid.WalkSpeed ~= Config.WalkSpeed then
            humanoid.WalkSpeed = Config.WalkSpeed
        end
    end

    connect(RunService.Heartbeat, function()
        if not running or not Config.WalkSpeedOn then return end
        local humanoid = walkHumanoid()
        if not humanoid then return end
        walkFightResets(humanoid) -- rebinds automatically after a respawn
    end)

    walkSpeedReset = function()
        Config.WalkSpeedOn = false
        walkForgetFights()
        -- Hand the body back at the speed it had before the script touched it
        -- (dbTools restores its captured defaultWS on cleanup too).
        local humanoid = walkHumanoid()
        if humanoid and walkDefaultSpeed then
            humanoid.WalkSpeed = walkDefaultSpeed
        end
    end
end

--==== Y Lock (walk on a fixed Y via an invisible platform, ported from dbTools.lua) ====
local yPlat = nil

local function getYPlat()
    if not yPlat or not yPlat.Parent then
        yPlat = Instance.new("Part")
        yPlat.Name = "InvisPlatform"
        yPlat.Size = Vector3.new(60, 1, 60)
        yPlat.Anchored = true
        yPlat.CanCollide = true
        yPlat.CanQuery = false
        yPlat.CanTouch = false
        yPlat.Transparency = 1
        yPlat.Massless = true
        yPlat.Parent = workspace
    end
    return yPlat
end

connect(RunService.RenderStepped, function()
    if not running or not Config.YLock then
        if yPlat and yPlat.Parent then yPlat.CFrame = CFrame.new(0, -500, 0) end
        return
    end
    local root = localRoot()
    if not root or not Config.YTarget then return end
    getYPlat().CFrame = CFrame.new(root.Position.X, Config.YTarget - 0.5, root.Position.Z)
end)

yLockReset = function()
    Config.YLock = false
    if yPlat then
        pcall(function() yPlat:Destroy() end)
        yPlat = nil
    end
end

--==== Name Tags (ESP billboards for other players in game, ported from dbTools.lua) ====
local function isInGame(plr)
    if not (plr and plr.GetAttribute) then return false end
    return plr:GetAttribute("IsInGame") == true
end

local function ensureEspTag(plr)
    if not Config.NameTags then return end
    if not (plr and plr.Character) then return end
    local c = plr.Character
    if not isInGame(plr) then return end
    local head = c:FindFirstChild("Head")
    if not head then return end
    if head:FindFirstChild("ESP_Tag") then return end
    local bg = Instance.new("BillboardGui")
    bg.Name = "ESP_Tag"
    bg.Adornee = head
    bg.Size = UDim2.new(0, 160, 0, 20)
    bg.StudsOffset = Vector3.new(0, 2.5, 0)
    bg.AlwaysOnTop = true
    bg.MaxDistance = 99999
    bg.Parent = head
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, 0, 1, 0)
    l.BackgroundTransparency = 0.7
    l.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    l.Text = plr.DisplayName
    l.TextColor3 = Color3.fromRGB(0, 255, 0)
    l.TextSize = 13
    l.Font = Enum.Font.GothamBold
    l.Parent = bg
end

local function destroyEspTag(plr)
    if not (plr and plr.Character) then return end
    local head = plr.Character:FindFirstChild("Head")
    if not head then return end
    local t = head:FindFirstChild("ESP_Tag")
    if t then pcall(function() t:Destroy() end) end
end

-- Called when Name Tags turns on and every 0.5 s while it stays on. This
-- covers players already in game, respawns, and the IsInGame attribute
-- changing while a round starts or ends.
nameTagsRefresh = function()
    for _, plr in ipairs(Players:GetPlayers()) do
        if Config.NameTags and isInGame(plr) then
            ensureEspTag(plr)
        else
            destroyEspTag(plr)
        end
    end
end

nameTagsReset = function()
    Config.NameTags = false
    for _, plr in ipairs(Players:GetPlayers()) do
        destroyEspTag(plr)
    end
end

connect(Players.PlayerAdded, function(plr)
    if Config.NameTags then
        task.defer(function()
            if Config.NameTags then ensureEspTag(plr) end
        end)
    end
end)

if Config.NameTags then
    nameTagsRefresh()
end

--==== Follow (teleport-list follow, ported from dbTools.lua) ====
local function getPlayerRootById(userId)
    local plr = Players:GetPlayerByUserId(userId)
    if not (plr and plr.Character) then return nil end
    return getHRP(plr.Character)
end

local followActive = false

connect(RunService.RenderStepped, function()
    if not running or not Config.FollowEnabled then
        if followActive then
            followActive = false
            local root = localRoot()
            if root then
                pcall(function()
                    root.CFrame = CFrame.new(root.Position) * (root.CFrame - root.CFrame.Position)
                end)
            end
        end
        return
    end
    local troot = getPlayerRootById(Config.FollowUserId or 0)
    local root = localRoot()
    if not (root and troot and troot.Parent) then return end
    followActive = true
    pcall(function()
        root.CFrame = troot.CFrame * (root.CFrame - root.CFrame.Position)
    end)
end)

followReset = function() Config.FollowEnabled = false end

--==== Saved Position lock (toggle TP button = keep teleported there) ====--
-- Clicking a saved position's TP button starts locking the character to that
-- CFrame every frame; clicking the same button again (or removing the row)
-- stops the lock.
connect(RunService.RenderStepped, function()
    if not running or not activePosition then return end
    local root = localRoot()
    if root and root.Parent then
        pcall(function()
            root.CFrame = activePosition.cf
        end)
    end
end)

do
--==== Disable 3D Rendering (ported from stizzyAP.lua) ====--
-- 3D off leaves a white backdrop behind the menu, so a black ScreenGui is
-- placed behind everything; turning it back on restores rendering and
-- destroys the backdrop.
local disable3DBlack = nil

local function set3DEnabled(enabled)
    pcall(function()
        RunService:Set3dRenderingEnabled(enabled)
    end)
    if enabled then
        if disable3DBlack then
            pcall(function() disable3DBlack:Destroy() end)
            disable3DBlack = nil
        end
        return
    end
    if disable3DBlack and disable3DBlack.Parent then return end
    pcall(function()
        local sg = Instance.new("ScreenGui")
        sg.Name = "AutoParryScratchV2_Black"
        sg.IgnoreGuiInset = true
        sg.ResetOnSpawn = false
        sg.DisplayOrder = -1
        local backdrop = Instance.new("Frame")
        backdrop.Size = UDim2.fromScale(1, 1)
        backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
        backdrop.BorderSizePixel = 0
        backdrop.Parent = sg
        sg.Parent = uiParent
        disable3DBlack = sg
    end)
end

disable3DApply = function(on)
    if on then
        set3DEnabled(false)
    else
        set3DEnabled(true)
    end
end
end

do
--==== Parry Range Ring (ported from stizzyAP.lua) ====--
-- A thin red outline on the floor around the player showing the effective
-- parry radius. It brightens/thickens while a tracked ball approaches and
-- follows the computed radius, otherwise the configured Parry Distance.
local parryRingFolder = nil
local parryRingAdornment = nil
local parryRingShown = 0
local parryRingRay = RaycastParams.new()
parryRingRay.FilterType = Enum.RaycastFilterType.Exclude
parryRingRay.IgnoreWater = true

local function ensureParryRing()
    if parryRingAdornment and parryRingAdornment.Parent then
        return parryRingAdornment
    end
    local ok, created = pcall(function()
        local folder = Instance.new("Folder")
        folder.Name = "AutoParryScratchV2_Ring"
        folder.Parent = uiParent
        local a = Instance.new("CylinderHandleAdornment")
        a.Name = "ParryRangeRing"
        a.Adornee = workspace.Terrain
        a.AlwaysOnTop = true
        a.ZIndex = 1
        a.Height = 0.05
        a.Color3 = Color3.fromRGB(255, 80, 80)
        a.Transparency = 0.55
        a.Visible = false
        a.Parent = folder
        parryRingFolder = folder
        parryRingAdornment = a
        return a
    end)
    if ok then return created end
    return nil
end

parryRingReset = function()
    if parryRingAdornment then
        pcall(function() parryRingAdornment.Visible = false end)
    end
    parryRingShown = 0
end

connect(RunService.RenderStepped, function(dt)
    if not running then return end
    if not Config.ParryRangeRing then
        if parryRingAdornment and parryRingAdornment.Visible then
            pcall(function() parryRingAdornment.Visible = false end)
        end
        parryRingShown = 0
        return
    end
    local character = LocalPlayer.Character
    local root = localRoot()
    local hum = character and character:FindFirstChildWhichIsA("Humanoid")
    if not (root and root.Parent and character) or (hum and hum.Health <= 0) then
        if parryRingAdornment then
            pcall(function() parryRingAdornment.Visible = false end)
        end
        return
    end

    local targetR = extraHooks.effectiveParryDistance()
    local targeted = false
    if Config.AutoParry and gBest and gBest.Radius and gBest.Radius > 0 then
        targetR = gBest.Radius
        targeted = gBest.Approaching == true
    end
    if targetR < 1 then targetR = 1 end
    if parryRingShown <= 0 then
        parryRingShown = targetR
    else
        parryRingShown = parryRingShown + (targetR - parryRingShown) * math.min(1, (dt or 0.016) * 12)
    end

    local floorPos
    pcall(function()
        parryRingRay.FilterDescendantsInstances = { character, workspace.CurrentCamera }
        local hit = workspace:Raycast(root.Position, Vector3.new(0, -40, 0), parryRingRay)
        floorPos = hit and hit.Position or (root.Position - Vector3.new(0, 3, 0))
    end)
    if not floorPos then floorPos = root.Position - Vector3.new(0, 3, 0) end
    floorPos = floorPos + Vector3.new(0, 0.12, 0)

    local a = ensureParryRing()
    if not a then return end
    local width = targeted and 0.7 or 0.4
    a.Radius = parryRingShown
    a.InnerRadius = math.max(parryRingShown - width, 0)
    a.CFrame = CFrame.new(floorPos) * CFrame.Angles(math.pi / 2, 0, 0)
    a.Transparency = targeted and 0.15 or 0.55
    a.Visible = true
end)

extraHooks.parryRingReset = parryRingReset
extraHooks.parryRingCleanup = function()
    extraHooks.parryRingReset()
    if parryRingFolder then
        pcall(function() parryRingFolder:Destroy() end)
        parryRingFolder = nil
    end
    parryRingAdornment = nil
end
end

do
--==== Auto Curve (ported directly from stizzyAP.lua) ====--
-- Picks the exact same curve direction stizzyAP.lua turns the camera to,
-- but here the direction is substituted into the game's own cam-look
-- replicator table (CamLookReplicator.CurrentCamLook). The real camera is
-- never modified, so the player's view stays completely still while the
-- server still receives the same aim vector.
-- Modes: random, nearest, farthest, randomplayer, up.
local autoCurveAimDir = nil
local autoCurveAimUntil = 0
local autoCurveRandomModes = { "nearest", "farthest", "randomplayer", "up" }
local autoCurveReplicator = nil
local autoCurveReplicatorState = nil
local autoCurveReplicatorOriginalMt = nil
local autoCurveReplicatorChecked = false
local autoCurveReplicatorNextTry = 0

local function autoCurveCurveDir()
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    local cf = cam.CFrame
    local flat = cf.LookVector * Vector3.new(1, 0, 1)
    if flat.Magnitude > 0.01 then
        flat = flat.Unit
    else
        flat = Vector3.new(0, 0, -1)
    end
    local mode = Config.AutoCurveMode or "random"
    if mode == "random" then
        mode = autoCurveRandomModes[math.random(4)]
    end
    if mode == "up" then
        return (flat * 0.45 + Vector3.yAxis * 0.9).Unit
    end
    if mode ~= "nearest" and mode ~= "farthest" and mode ~= "randomplayer" then
        mode = "randomplayer"
    end
    local character = LocalPlayer.Character
    local hrp = character and getHRP(character)
    if not (hrp and hrp.Parent) then return nil end

    -- Player modes consider every other player in the server (like dbTools'
    -- full teleport list), not just players within a live round or 300 studs.
    local best, bestValue = nil, nil
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local chr = plr.Character
            local root = chr and getHRP(chr)
            local hum = chr and chr:FindFirstChildOfClass("Humanoid")
            if root and root.Parent and (not hum or hum.Health > 0) then
                local dd = (root.Position - hrp.Position).Magnitude
                local value
                if mode == "nearest" then
                    value = -dd
                elseif mode == "farthest" then
                    value = dd
                else
                    value = math.random()
                end
                if not bestValue or value > bestValue then
                    best, bestValue = root, value
                end
            end
        end
    end
    if not best then return nil end
    local dir = best.Position - cf.Position
    if dir.Magnitude < 0.001 then return nil end
    return dir.Unit
end

local function autoCurveRestoreReplicator()
    if autoCurveReplicator then
        pcall(function()
            rawset(autoCurveReplicator, "CurrentCamLook",
                autoCurveReplicatorState and autoCurveReplicatorState.Real or Vector3.new())
            setmetatable(autoCurveReplicator, autoCurveReplicatorOriginalMt)
        end)
    end
    autoCurveReplicator = nil
    autoCurveReplicatorState = nil
    autoCurveReplicatorOriginalMt = nil
end

local function autoCurveInstallReplicator(now)
    if autoCurveReplicator then return true end
    if autoCurveReplicatorChecked and now < autoCurveReplicatorNextTry then
        return false
    end
    autoCurveReplicatorChecked = true
    autoCurveReplicatorNextTry = now + 2

    local module = nil
    pcall(function()
        local playerScripts = LocalPlayer:FindFirstChild("PlayerScripts")
        local root = playerScripts and playerScripts:FindFirstChild("LocalCamLookReplicator")
        if root then
            local child = root:FindFirstChild("CamLookReplicator") or root
            if child:IsA("ModuleScript") then module = child end
        end
        if not module then
            local starter = game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts")
            local sroot = starter and starter:FindFirstChild("LocalCamLookReplicator")
            local schild = sroot and (sroot:FindFirstChild("CamLookReplicator") or sroot)
            if schild and schild:IsA("ModuleScript") then module = schild end
        end
    end)
    if not module then return false end
    local okReq, replicator = pcall(require, module)
    if not okReq or type(replicator) ~= "table" then return false end

    local originalMt = getmetatable(replicator)
    if type(originalMt) == "table" and originalMt.__AutoCurveState then
        -- Already hooked by an earlier run; reuse the existing state.
        autoCurveReplicator = replicator
        autoCurveReplicatorState = originalMt.__AutoCurveState
        autoCurveReplicatorOriginalMt = originalMt.__AutoCurveOriginalMt
        return true
    end

    local state = {
        Real = rawget(replicator, "CurrentCamLook") or Vector3.new(),
    }
    local hookMt = {
        __AutoCurveState = state,
        __AutoCurveOriginalMt = originalMt,
        __index = function(tbl, key)
            if key == "CurrentCamLook" then
                if Config.AutoCurve and autoCurveAimDir
                    and os.clock() < autoCurveAimUntil then
                    return autoCurveAimDir
                end
                return state.Real
            end
            if type(originalMt) == "table" then
                local idx = rawget(originalMt, "__index")
                if type(idx) == "function" then
                    return idx(tbl, key)
                elseif type(idx) == "table" then
                    return idx[key]
                end
            end
            return nil
        end,
        __newindex = function(tbl, key, value)
            if key == "CurrentCamLook" then
                state.Real = value
                return
            end
            if type(originalMt) == "table" then
                local ni = rawget(originalMt, "__newindex")
                if type(ni) == "function" then
                    ni(tbl, key, value)
                    return
                end
            end
            rawset(tbl, key, value)
        end,
    }
    local okHook = pcall(function()
        rawset(replicator, "CurrentCamLook", nil)
        setmetatable(replicator, hookMt)
    end)
    if not okHook then
        pcall(function() rawset(replicator, "CurrentCamLook", state.Real) end)
        return false
    end
    autoCurveReplicator = replicator
    autoCurveReplicatorState = state
    autoCurveReplicatorOriginalMt = originalMt
    return true
end

autoCurveEnable = function()
    local now = os.clock()
    return autoCurveInstallReplicator(now)
end

autoCurveOnParry = function()
    if not Config.AutoCurve then return end
    if not autoCurveReplicator then
        autoCurveInstallReplicator(os.clock())
    end
    local dir = autoCurveCurveDir()
    if dir then
        autoCurveAimDir = dir
        autoCurveAimUntil = os.clock() + 0.75
    end
end

autoCurveCleanup = function()
    autoCurveAimDir = nil
    autoCurveAimUntil = 0
    autoCurveRestoreReplicator()
    autoCurveReplicatorChecked = false
    autoCurveReplicatorNextTry = 0
end

local function autoCurveStep(now)
    if not Config.AutoCurve then
        if autoCurveAimDir and os.clock() >= autoCurveAimUntil then
            autoCurveAimDir = nil
        end
        return
    end
    if not autoCurveReplicator then
        autoCurveInstallReplicator(now)
    end
    if autoCurveAimDir and os.clock() >= autoCurveAimUntil then
        autoCurveAimDir = nil
    end
end

extraHooks.autoCurveStep = autoCurveStep
extraHooks.autoCurveCleanup = autoCurveCleanup

end

do
--==== Auto Play (accept "Yes" / "Agree" question prompts) ====--
-- Games ask questions through TextButtons, ImageButtons, or icon buttons whose
-- label lives in a child TextLabel (the dump showed PlayerGui.PROMPT's
-- ImageButton Name="Yes" with TextLabel "Yes"). When Auto Play is on, find a
-- visible affirmative button and activate it. Activation tries executor signal
-- helpers first (bypasses input sinks / overlays), then falls back to real
-- mouse/touch injection, cycling methods if a prompt persists.
local autoPlayAcceptWords = {
    yes = true, y = true, yea = true, yeah = true, yep = true, yup = true,
    agree = true, iagree = true, accept = true, confirm = true,
    ok = true, okay = true, allow = true, sure = true,
    proceed = true, continue = true, resume = true, retry = true,
    replay = true, again = true, playagain = true, tryagain = true,
    gotit = true, next = true,
}
local autoPlayClicked = {}
local autoPlayAttempts = {}
local autoPlayNextScan = 0
local autoPlayNextClean = 0
local autoPlayTouchSeq = 0

local function autoPlayNormalize(text)
    local t = string.lower(text or "")
    t = t:gsub("<.->", "")
    t = t:gsub("[%s%p]", "")
    t = t:gsub("button$", "")
    t = t:gsub("btn$", "")
    t = t:gsub("text$", "")
    return t
end

local function autoPlayIsAccept(text)
    local t = autoPlayNormalize(text)
    if t == "" or #t > 24 then return false end
    if autoPlayAcceptWords[t] then return true end
    if t:sub(1, 3) == "yes" then return true end
    if t:sub(1, 5) == "agree" then return true end
    if t:sub(1, 6) == "accept" then return true end
    return false
end

local function autoPlayShown(obj)
    local node = obj
    while node and node ~= game do
        if node:IsA("GuiObject") then
            if not node.Visible then return false end
        elseif node:IsA("LayerCollector") then
            local ok, enabled = pcall(function() return node.Enabled end)
            if ok and enabled == false then return false end
        elseif node:IsA("PlayerGui") then
            break
        end
        node = node.Parent
    end
    return true
end

local function autoPlayButtonIsAccept(obj)
    if autoPlayIsAccept(obj.Name) then return true end
    if obj:IsA("TextButton") and autoPlayIsAccept(obj.Text) then return true end
    -- ImageButton prompts often keep their label in a child TextLabel.
    local ok, desc = pcall(function() return obj:GetDescendants() end)
    if ok and desc then
        local checked = 0
        for _, child in ipairs(desc) do
            checked = checked + 1
            if checked > 12 then break end
            if child:IsA("TextLabel") or child:IsA("TextButton") then
                local childText = child.Text
                if autoPlayIsAccept(childText) then return true end
            end
        end
    end
    return false
end

local function autoPlayFire(signal)
    if not signal then return false end
    local sigType = (typeof and typeof(signal)) or type(signal)
    if sigType ~= "RBXScriptSignal" then return false end
    if type(firesignal) == "function" then
        local ok = pcall(firesignal, signal)
        if ok then return true end
    end
    if type(getconnections) == "function" then
        local ok, conns = pcall(getconnections, signal)
        if ok and type(conns) == "table" and #conns > 0 then
            local fired = false
            for _, conn in ipairs(conns) do
                if type(conn) == "table" then
                    if type(conn.Fire) == "function" then
                        if pcall(function() conn:Fire() end) then fired = true end
                    elseif type(conn.Function) == "function" then
                        if pcall(conn.Function) then fired = true end
                    end
                end
            end
            if fired then return true end
        end
    end
    return false
end

local function autoPlayTouchTap(x, y)
    autoPlayTouchSeq = autoPlayTouchSeq % 99999 + 1
    local id = 600000 + autoPlayTouchSeq
    pcall(function()
        VirtualInputManager:SendTouchEvent(id, Enum.UserInputState.Begin.Value, x, y)
    end)
    task.delay(0.05, function()
        pcall(function()
            VirtualInputManager:SendTouchEvent(id, Enum.UserInputState.End.Value, x, y)
        end)
    end)
end

local function autoPlayMouseTap(x, y)
    -- VirtualInputManager:SendMouseMoveEvent(x, y, layerCollector) takes 3
    -- args and SendMouseButtonEvent needs the trailing repeatCount (1), so the
    -- earlier (x, y, 0, game) call errored and left the cursor in place.
    pcall(function()
        VirtualInputManager:SendMouseMoveEvent(x, y, nil)
    end)
    task.delay(0.02, function()
        pcall(function()
            VirtualInputManager:SendMouseButtonEvent(x, y, 0, true, nil, 1)
        end)
        task.delay(0.05, function()
            pcall(function()
                VirtualInputManager:SendMouseButtonEvent(x, y, 0, false, nil, 1)
            end)
        end)
    end)
end

local function autoPlayActivate(obj, x, y, attempt)
    -- Attempt 1 uses a real pointer tap first (cursor visibly lands on the
    -- button); later attempts cycle signal helpers for prompts covered by an
    -- input sinker or overlay, then the other input family.
    local step = (attempt - 1) % 5 + 1
    if step == 1 then
        if IS_TOUCH_DEVICE then
            autoPlayTouchTap(x, y)
        else
            autoPlayMouseTap(x, y)
        end
        return
    elseif step == 2 then
        if autoPlayFire(obj.MouseButton1Click) then return end
    elseif step == 3 then
        if autoPlayFire(obj.Activated) then return end
    elseif step == 4 then
        if autoPlayFire(obj.MouseButton1Down) then return end
    elseif step == 5 then
        if IS_TOUCH_DEVICE then
            autoPlayMouseTap(x, y)
        else
            autoPlayTouchTap(x, y)
        end
        return
    end
    -- Signal helper unavailable or had no effect: fall through to a real tap.
    if IS_TOUCH_DEVICE then
        autoPlayTouchTap(x, y)
    else
        autoPlayMouseTap(x, y)
    end
end

-- AbsolutePosition is relative to the ScreenGui's layer origin. When a
-- ScreenGui has IgnoreGuiInset=false (the game's PROMPT GUI does), that layer
-- starts below the top bar (~58px on mobile), while VirtualInputManager mouse
-- and touch coordinates are screen pixels. Add the GuiService inset so taps
-- land on the button instead of above it.
local function autoPlayScreenInset(obj)
    local node = obj
    while node and node ~= game do
        if node:IsA("ScreenGui") then
            local ok, ignore = pcall(function() return node.IgnoreGuiInset end)
            if ok and ignore then return Vector2.zero end
            break
        end
        node = node.Parent
    end
    local ok, topLeft = pcall(function() return GuiService:GetGuiInset() end)
    if ok and typeof(topLeft) == "Vector2" then
        return topLeft
    end
    return Vector2.zero
end

local function autoPlayStep(now)
    if now < autoPlayNextScan then return end
    autoPlayNextScan = now + 0.15

    if now >= autoPlayNextClean then
        autoPlayNextClean = now + 5
        for button, clickedAt in pairs(autoPlayClicked) do
            if now - clickedAt > 5 then
                autoPlayClicked[button] = nil
                autoPlayAttempts[button] = nil
            end
        end
    end

    local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not playerGui then return end
    local camera = workspace.CurrentCamera
    local viewport = camera and camera.ViewportSize or Vector2.new(1280, 720)

    for _, obj in ipairs(playerGui:GetDescendants()) do
        if obj:IsA("GuiButton")
            and (autoPlayClicked[obj] or 0) + 1.2 <= now
            and not (gui and obj:IsDescendantOf(gui))
            and autoPlayShown(obj) then
            local okGeom, pos, size = pcall(function()
                return obj.AbsolutePosition, obj.AbsoluteSize
            end)
            if okGeom and size.X > 4 and size.Y > 4 then
                local inset = autoPlayScreenInset(obj)
                local tapX = pos.X + size.X * 0.5 + inset.X
                local tapY = pos.Y + size.Y * 0.5 + inset.Y
                if tapX >= 0 and tapY >= 0
                    and tapX <= viewport.X + 1 and tapY <= viewport.Y + 1
                    and autoPlayButtonIsAccept(obj) then
                    local attempt = (autoPlayAttempts[obj] or 0) + 1
                    autoPlayAttempts[obj] = attempt
                    autoPlayClicked[obj] = now
                    autoPlayActivate(obj, tapX, tapY, attempt)
                    return -- one prompt per scan; the next tick picks up the next
                end
            end
        end
    end
end

extraHooks.autoPlayStep = autoPlayStep

end

local function hasHighWinPlayer(minWins)
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.UserId ~= LocalPlayer.UserId then
            local stats = plr:FindFirstChild("leaderstats")
            if stats then
                -- Death Ball puts Wins in leaderstats, shown in the tab list.
                local wins = stats:FindFirstChild("🏆 Wins")
                    or stats:FindFirstChild("Wins")
                if not wins then
                    for _, child in ipairs(stats:GetChildren()) do
                        if child:IsA("ValueBase")
                            and string.find(string.lower(child.Name), "wins", 1, true) then
                            wins = child
                            break
                        end
                    end
                end
                if wins then
                    local ok, raw = pcall(function() return wins.Value end)
                    local value = nil
                    if ok then value = tonumber(raw) end
                    if value and value >= minWins then
                        return true
                    end
                end
            end
        end
    end
    return false
end

--==== Auto Rejoin ====--
local function initAutoRejoin()
    -- Rejoins after a kick or disconnect.
    --   exact - the same server (same JobId)
    --   new   - a different server, lowest ping first (closest region)
    --
    -- The disconnect prompt (GuiService) is the main detector: LocalPlayer
    -- and Heartbeat can stop or stay silent when the client is disconnected.
    local rejoinState = {
        retrying = false,
        promptError = false,
        playerGone = false,
        cachedJob = nil,
        fetching = false,
        nextFetch = 0,
        pollAt = 0,
        delayEnd = nil,
        winCheckAt = 0,
        winHit = false,
    }
    local ServerJson = game:GetService("HttpService")
    local GuiService = game:GetService("GuiService")
    local TeleportService = game:GetService("TeleportService")
    local Localization = game:GetService("LocalizationService")
    local FATAL_CODES = {
        "DisconnectSecurityKeyMismatch",
        "DisconnectNewSecurityKeyMismatch",
        "DisconnectDuplicateTicket",
        "DisconnectWrongVersion",
        "DisconnectProtocolMismatch",
        "DisconnectBadhash",
        "DisconnectDuplicatePlayer",
        "DisconnectCloudEditKick",
        "DisconnectOnRemoteSysStats",
    }

    local function isFatalCode(code)
        for _, name in ipairs(FATAL_CODES) do
            local ok, item = pcall(function() return Enum.ConnectionError[name] end)
            if ok and code == item then return true end
        end
        return false
    end

    local function urlEncode(value)
        return (tostring(value):gsub("[^%w%-%._~]", function(ch)
            return string.format("%%%02X", string.byte(ch))
        end))
    end

    local function rejoinHttpGet(url)
        if type(request) == "function" then
            local ok, res = pcall(request, { Url = url, Method = "GET" })
            if ok and type(res) == "table" and type(res.Body) == "string" then
                return res.Body
            end
        end
        if type(http_request) == "function" then
            local ok, res = pcall(http_request, { Url = url, Method = "GET" })
            if ok and type(res) == "table" and type(res.Body) == "string" then
                return res.Body
            end
        end
        local ok0, body0 = pcall(function() return ServerJson:GetAsync(url) end)
        if ok0 and type(body0) == "string" then return body0 end
        local ok1, body1 = pcall(function() return game:HttpGetAsync(url) end)
        if ok1 and type(body1) == "string" then return body1 end
        local ok2, body2 = pcall(function() return game:HttpGet(url) end)
        if ok2 and type(body2) == "string" then return body2 end
        return nil
    end

    -- Closest-region server picking (New mode):
    --  1. Public server list for player counts (> 6 players, not full).
    --  2. RoValra public API maps each JobId to its datacenter region.
    --  3. Pick your own country first, then EU countries (UK, France, Germany,
    --     Netherlands, ...). Roblox matchmaking is the last fallback.
    local EU_PRIORITY = {
        "GB", "IE", "FR", "BE", "NL", "DE", "LU", "CH", "AT",
        "ES", "PT", "IT", "DK", "SE", "NO", "FI", "PL", "CZ",
    }
    local COUNTRY_NAMES = {
        ["United Kingdom"] = "GB", ["Ireland"] = "IE", ["France"] = "FR",
        ["Germany"] = "DE", ["Netherlands"] = "NL", ["Belgium"] = "BE",
        ["Luxembourg"] = "LU", ["Switzerland"] = "CH", ["Austria"] = "AT",
        ["Spain"] = "ES", ["Portugal"] = "PT", ["Italy"] = "IT",
        ["Denmark"] = "DK", ["Sweden"] = "SE", ["Norway"] = "NO",
        ["Finland"] = "FI", ["Poland"] = "PL",
        ["Czech Republic"] = "CZ", ["Czechia"] = "CZ",
    }
    local LOCALE_COUNTRY = {
        ["en-gb"] = "GB", ["en-us"] = "US", ["en-au"] = "AU", ["en-ca"] = "CA",
        ["de-de"] = "DE", ["fr-fr"] = "FR", ["nl-nl"] = "NL", ["es-es"] = "ES",
        ["it-it"] = "IT", ["pt-br"] = "BR", ["pt-pt"] = "PT", ["pl-pl"] = "PL",
        ["sv-se"] = "SE", ["no-no"] = "NO", ["da-dk"] = "DK", ["fi-fi"] = "FI",
        ["cs-cz"] = "CZ", ["tr-tr"] = "TR", ["ru-ru"] = "RU", ["ja-jp"] = "JP",
        ["ko-kr"] = "KR", ["zh-cn"] = "CN", ["zh-tw"] = "TW", ["id-id"] = "ID",
        ["fil-ph"] = "PH", ["th-th"] = "TH", ["vi-vn"] = "VN",
    }
    local userCountry = nil
    local pickCooldownUntil = 0
    local picking = false

    local function getUserCountry()
        if userCountry then return userCountry end
        local ok, code = pcall(function()
            return Localization:GetCountryRegionForPlayerAsync(LocalPlayer)
        end)
        if ok and type(code) == "string" and #code == 2 then
            userCountry = string.upper(code)
            return userCountry
        end
        local okAttr, attr = pcall(function()
            return LocalPlayer:GetAttribute("CountryRegionCodeReplicate")
        end)
        if okAttr and type(attr) == "string" and #attr == 2 then
            userCountry = string.upper(attr)
            return userCountry
        end
        local okProp, prop = pcall(function()
            return LocalPlayer.CountryRegionCodeReplicate
        end)
        if okProp and type(prop) == "string" and #prop == 2 then
            userCountry = string.upper(prop)
            return userCountry
        end
        local okLocale, locale = pcall(function() return Localization.RobloxLocaleId end)
        if okLocale and type(locale) == "string" then
            userCountry = LOCALE_COUNTRY[locale:lower()]
        end
        if not userCountry then userCountry = "GB" end
        return userCountry
    end

    local function priorityCountries()
        local list, seen = {}, {}
        local home = getUserCountry()
        if type(home) == "string" and home ~= "" then
            list[#list + 1] = home
            seen[home] = true
        end
        for _, code in ipairs(EU_PRIORITY) do
            if not seen[code] then
                list[#list + 1] = code
                seen[code] = true
            end
        end
        return list
    end

    local function fetchPublicServers()
        local now = os.clock()
        if now < pickCooldownUntil then return nil end
        pickCooldownUntil = now + 4
        local body = rejoinHttpGet(string.format(
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100",
            game.PlaceId))
        if not body then return nil end
        local decoded
        local okDecode = pcall(function() decoded = ServerJson:JSONDecode(body) end)
        if not okDecode or type(decoded) ~= "table" or type(decoded.data) ~= "table" then
            return nil
        end
        local list = {}
        for _, srv in ipairs(decoded.data) do
            if type(srv) == "table" and type(srv.id) == "string" and srv.id ~= game.JobId then
                local playing = tonumber(srv.playing) or 0
                local maxPlayers = tonumber(srv.maxPlayers) or 0
                if playing > 0 and (maxPlayers <= 0 or playing < maxPlayers) then
                    list[#list + 1] = {
                        id = srv.id,
                        playing = playing,
                        ping = tonumber(srv.ping) or math.huge,
                    }
                end
            end
        end
        -- Busy servers (over 6 players) first so they get region lookup first.
        table.sort(list, function(a, b)
            local aOver = a.playing > 6
            local bOver = b.playing > 6
            if aOver ~= bOver then return aOver end
            if a.playing ~= b.playing then return a.playing > b.playing end
            return a.ping < b.ping
        end)
        return list
    end

    local function annotateRegions(servers)
        local regions = {}
        local index = 1
        local limit = math.min(#servers, 80)
        while index <= limit do
            local ids = {}
            local last = math.min(index + 39, limit)
            for i = index, last do ids[#ids + 1] = servers[i].id end
            local url = string.format(
                "https://apis.rovalra.com/v1/servers/details?place_id=%d&server_ids=%s",
                game.PlaceId, table.concat(ids, ","))
            local body = rejoinHttpGet(url)
            if body then
                local decoded
                local okDecode = pcall(function() decoded = ServerJson:JSONDecode(body) end)
                if okDecode and type(decoded) == "table" and type(decoded.servers) == "table" then
                    for _, detail in ipairs(decoded.servers) do
                        if type(detail) == "table" and type(detail.server_id) == "string" then
                            local code = detail.region_code
                            if type(code) ~= "string" or code == "" then
                                code = COUNTRY_NAMES[detail.country]
                            end
                            if type(code) == "string" and code ~= "" then
                                regions[detail.server_id] = string.upper(code)
                            end
                        end
                    end
                end
            end
            index = last + 1
        end
        return regions
    end

    local function pickNewServer()
        if picking then return nil end
        picking = true
        local servers = fetchPublicServers()
        if not servers or #servers == 0 then
            picking = false
            return nil
        end
        local regions = annotateRegions(servers)
        picking = false
        local priority = priorityCountries()
        -- 1) Own region first, then EU countries, with more than 6 players.
        for _, country in ipairs(priority) do
            local best, bestPing = nil, math.huge
            for _, srv in ipairs(servers) do
                if regions[srv.id] == country and srv.playing > 6 then
                    if srv.ping < bestPing
                        or (srv.ping == bestPing and best and srv.playing > best.playing) then
                        best, bestPing = srv, srv.ping
                    end
                end
            end
            if best then return best.id end
        end
        -- 2) Same regions even with 6 or fewer players: pick the fullest one.
        for _, country in ipairs(priority) do
            local best = nil
            for _, srv in ipairs(servers) do
                if regions[srv.id] == country then
                    if not best or srv.playing > best.playing
                        or (srv.playing == best.playing and srv.ping < best.ping) then
                        best = srv
                    end
                end
            end
            if best then return best.id end
        end
        return nil
    end

    local function refreshRejoinServer()
        if rejoinState.fetching then return end
        rejoinState.fetching = true
        task.spawn(function()
            local ok, jobId = pcall(pickNewServer)
            if ok and type(jobId) == "string" then
                rejoinState.cachedJob = jobId
            end
            rejoinState.fetching = false
        end)
    end

    local function attemptRejoin()
        local player = LocalPlayer
        local mode = Config.AutoRejoinMode or "exact"
        if mode == "exact" then
            if type(game.JobId) ~= "string" or game.JobId == "" then return false end
            return pcall(function()
                TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, player)
            end)
        end
        local jobId = rejoinState.cachedJob
        rejoinState.cachedJob = nil
        if type(jobId) ~= "string" or jobId == "" or jobId == game.JobId then
            local okPick, picked = pcall(pickNewServer)
            if okPick and type(picked) == "string" then
                jobId = picked
            end
        end
        local ok = false
        if type(jobId) == "string" and jobId ~= "" and jobId ~= game.JobId then
            ok = pcall(function()
                TeleportService:TeleportToPlaceInstance(game.PlaceId, jobId, player)
            end)
        end
        if not ok then
            -- Last resort: normal matchmaking join (Roblox picks the closest
            -- region to you).
            ok = pcall(function() TeleportService:Teleport(game.PlaceId, player) end)
        end
        return ok
    end

    local function totalDelay()
        local h = tonumber(Config.AutoRejoinHours) or 0
        local m = tonumber(Config.AutoRejoinMinutes) or 0
        local s = tonumber(Config.AutoRejoinSeconds) or 0
        return math.max(0, math.floor(h)) * 3600
            + math.max(0, math.floor(m)) * 60
            + math.max(0, math.floor(s))
    end

    local function otherPlayerCount()
        local count = 0
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer and plr.UserId ~= LocalPlayer.UserId then
                count = count + 1
            end
        end
        return count
    end

    local function startRejoinLoop(force)
        if rejoinState.retrying or not Config.AutoRejoin then return end
        -- While the Activate-after-duration timer runs, wait for it.
        if rejoinState.delayEnd ~= nil then return end
        RuntimeLog.Log("REJOIN", "startRejoinLoop force=" .. tostring(force)
            .. " mode=" .. tostring(Config.AutoRejoinMode))
        rejoinState.retrying = true
        task.spawn(function()
            for _ = 1, 15 do
                if not running or not Config.AutoRejoin then break end
                pcall(attemptRejoin)
                task.wait(force and 1.5 or 2)
                if not force and not rejoinState.promptError and not rejoinState.playerGone then break end
            end
            rejoinState.retrying = false
        end)
    end

    -- Called when the feature toggle is switched on (or the delay settings
    -- change). With Activate after duration ON it starts the countdown. When
    -- the countdown ends, or with the delay OFF, it rejoins right away.
    autoRejoinForce = function()
        if not Config.AutoRejoin then return end
        if Config.AutoRejoinDelayOn then
            local total = totalDelay()
            if total > 0 then
                rejoinState.delayEnd = os.clock() + total
                RuntimeLog.Log("REJOIN", "timer set seconds=" .. tostring(total))
                return
            end
        end
        rejoinState.delayEnd = nil
        startRejoinLoop(true)
    end

    local function promptDisconnected()
        local okCode, code = pcall(function() return GuiService:GetErrorCode() end)
        if okCode and isFatalCode(code) then return false end
        local okMsg, msg = pcall(function() return GuiService:GetErrorMessage() end)
        if okMsg and type(msg) == "string" and msg:lower():find("ban", 1, true) then
            return false
        end
        local okType, errType = pcall(function() return GuiService:GetErrorType() end)
        if okType and errType ~= nil then
            local okOK, okVal = pcall(function() return Enum.ConnectionError.OK end)
            local okD, disconnectType = pcall(function() return Enum.ConnectionError.DisconnectErrors end)
            local okT, teleportType = pcall(function() return Enum.ConnectionError.TeleportErrors end)
            if (okD and errType == disconnectType) or (okT and errType == teleportType) then
                return true
            end
            if okOK and errType == okVal then return false end
        end
        if okMsg and type(msg) == "string" and msg ~= "" then
            if okCode and code ~= nil then
                local okOK, okVal = pcall(function() return Enum.ConnectionError.OK end)
                if okOK and code == okVal then return false end
                return true
            end
        end
        return false
    end

    -- Trigger: the game shows a disconnect / kick / failed join prompt.
    pcall(function()
        connect(GuiService.ErrorMessageChanged, function()
            if not running then return end
            if promptDisconnected() then
                rejoinState.promptError = true
                if Config.AutoRejoin then startRejoinLoop() end
            else
                rejoinState.promptError = false
            end
        end)
    end)

    -- Trigger: the local player leaves the game (kick or disconnect).
    connect(LocalPlayer.AncestryChanged, function()
        if Config.AutoRejoin and not LocalPlayer:IsDescendantOf(game) then
            rejoinState.playerGone = true
            startRejoinLoop()
        end
    end)
    connect(LocalPlayer:GetPropertyChangedSignal("Parent"), function()
        if Config.AutoRejoin and LocalPlayer.Parent == nil then
            rejoinState.playerGone = true
            startRejoinLoop()
        end
    end)
    connect(Players.PlayerRemoving, function(plr)
        if plr == LocalPlayer and Config.AutoRejoin then
            rejoinState.playerGone = true
            startRejoinLoop()
        end
    end)

    connect(RunService.Heartbeat, function()
        if not running then return end
        if not Config.AutoRejoin then
            rejoinState.promptError = false
            rejoinState.playerGone = false
            rejoinState.delayEnd = nil
            rejoinState.winCheckAt = 0
            rejoinState.winHit = false
            return
        end
        local now = os.clock()
        local minRequired = nil
        if Config.AutoRejoinMinPlayersOn == true then
            minRequired = math.clamp(
                math.floor(tonumber(Config.AutoRejoinMinPlayers) or 3), 1, 10)
        end
        local winRequired = nil
        if Config.AutoRejoinMinWinsOn == true then
            winRequired = math.clamp(
                math.floor(tonumber(Config.AutoRejoinMinWins) or 1000), 1, 999999)
            if now >= rejoinState.winCheckAt then
                rejoinState.winCheckAt = now + 0.5
                rejoinState.winHit = hasHighWinPlayer(winRequired)
            end
        else
            rejoinState.winCheckAt = 0
            rejoinState.winHit = false
        end
        local minPlayersHit = minRequired ~= nil
            and otherPlayerCount() < minRequired
        local minWinsHit = winRequired ~= nil
            and rejoinState.winHit == true
        -- Minimum player amount and minimum wins have priority over the
        -- Activate-after-duration timer. When either rule is true, cancel the
        -- timer and rejoin now.
        if minPlayersHit or minWinsHit then
            rejoinState.delayEnd = nil
            startRejoinLoop(true)
        elseif not Config.AutoRejoinDelayOn and rejoinState.delayEnd ~= nil then
            -- The delay was switched off while waiting: rejoin now.
            rejoinState.delayEnd = nil
            startRejoinLoop(true)
        elseif rejoinState.delayEnd ~= nil and now >= rejoinState.delayEnd then
            -- The Activate-after-duration timer finished.
            rejoinState.delayEnd = nil
            startRejoinLoop(true)
        end
        local mode = Config.AutoRejoinMode or "exact"
        if mode == "new" and now >= rejoinState.nextFetch and not rejoinState.fetching then
            -- Roblox allows only about 3 server-list requests per minute, so
            -- refresh slowly (one list request every 30 s).
            rejoinState.nextFetch = now + 30
            refreshRejoinServer()
        end
        if now >= rejoinState.pollAt then
            rejoinState.pollAt = now + 0.5
            if not LocalPlayer or LocalPlayer.Parent == nil then
                rejoinState.playerGone = true
                startRejoinLoop()
            elseif not rejoinState.retrying and promptDisconnected() then
                rejoinState.promptError = true
                startRejoinLoop()
            end
        end
    end)
end
RuntimeLog.Log("ENGINE", "initAutoRejoin BEGIN")
initAutoRejoin()
RuntimeLog.Log("ENGINE", "initAutoRejoin END AutoRejoin=" .. tostring(Config.AutoRejoin))
-- If AutoRejoin starts enabled (default-loadout script), start a fresh timer
-- or rejoin right away without waiting for a manual toggle click. Every script
-- execution resets Config to its defaults, so the countdown starts again.
if Config.AutoRejoin and autoRejoinForce then autoRejoinForce() end

--==== Main loop ====--
-- Stagger the first hook scan slightly after load so frame 1 stays smooth.
local nextHookAttempt = os.clock() + 0.6
local nextPrune = 0
local nextNameTagRefresh = 0
RuntimeLog.FrameCount = 0
RuntimeLog.LastFrameAt = os.clock()
RuntimeLog.NextPulse = RuntimeLog.LastFrameAt + 2
RuntimeLog.MainBeatAt = RuntimeLog.LastFrameAt
RuntimeLog.MainPhase = "starting"
RuntimeLog.Watchdog = true
RuntimeLog.Log("LOOP", "main loop handler installed")

connect(RunService.Heartbeat, function()
    if not running then return end
    local now = os.clock()
    RuntimeLog.FrameCount = RuntimeLog.FrameCount + 1
    local frameGap = now - RuntimeLog.LastFrameAt
    RuntimeLog.LastFrameAt = now
    RuntimeLog.MainBeatAt = now
    if RuntimeLog.FrameCount == 1 then
        RuntimeLog.Log("LOOP", "first Heartbeat ran")
    end
    if frameGap > 0.5 then
        RuntimeLog.Log("FRAME_GAP", string.format("gap=%.3fs frame=%d stage=%s",
            frameGap, RuntimeLog.FrameCount, tostring(RuntimeLog.Stage)))
    end
    local loopBegan = os.clock()
    local okLoop, loopErr = pcall(function()
        RuntimeLog.MainPhase = "timings"
        refreshLiveTimings(now)
        refreshCameraMute()

        -- Track the ball only while a feature that needs it is on.
        RuntimeLog.MainPhase = "tracking"
        local tracking = Config.AutoParry or (Config.AutoWalk and Config.FollowBall)
        if tracking and not hookInstalled() and now >= nextHookAttempt then
            nextHookAttempt = now + 2
            RuntimeLog.Log("HOOK", "installBallHook BEGIN")
            local okHook, hookErr = pcall(installBallHook)
            RuntimeLog.Log("HOOK", "installBallHook END ok=" .. tostring(okHook)
                .. " err=" .. tostring(hookErr))
        end
        if tracking then
            scanFallbackBalls(now)
            sampleFallbackBalls(now)
        end

        -- With Auto Parry off no detection or parry work runs at all, so the
        -- default (all features off) state is completely idle.
        RuntimeLog.MainPhase = "autoparry_check"
        if Config.AutoParry then
            RuntimeLog.MainPhase = "refreshGuiButtons"
            refreshGuiButtons(now)
            RuntimeLog.MainPhase = "ability_guard"
            if extraHooks.abilityGuardStep then extraHooks.abilityGuardStep(now) end

            RuntimeLog.MainPhase = "decide"
            decideStep(now)
            RuntimeLog.MainPhase = "fire"
            fireStep(now)
            RuntimeLog.MainPhase = "skill"
            if extraHooks.skillStep then extraHooks.skillStep(now) end
            RuntimeLog.MainPhase = "blatant"
            if Config.Blatant or blatant.saved then blatantStep() end
        else
            gBest = nil
        end

        RuntimeLog.MainPhase = "nametags"
        if Config.NameTags and now >= nextNameTagRefresh then
            nextNameTagRefresh = now + 0.5
            if nameTagsRefresh then nameTagsRefresh() end
        end

        RuntimeLog.MainPhase = "curve"
        if extraHooks.autoCurveStep then extraHooks.autoCurveStep(now) end
        RuntimeLog.MainPhase = "autoplay"
        if Config.AutoPlay and extraHooks.autoPlayStep then extraHooks.autoPlayStep(now) end

        RuntimeLog.MainPhase = "prune"
        if now >= nextPrune then
            nextPrune = now + 3
            for body, entry in pairs(entries) do
                if not body.Parent and now - entry.HookTime > 3 then
                    entries[body] = nil
                end
            end
        end
        RuntimeLog.MainPhase = "idle"
    end)
    if not okLoop then
        RuntimeLog.Error("main loop", loopErr)
    end

    local loopCost = os.clock() - loopBegan
    if loopCost > 0.12 then
        RuntimeLog.Log("SLOW_LOOP", string.format("cost=%.3fs frame=%d stage=%s",
            loopCost, RuntimeLog.FrameCount, tostring(RuntimeLog.Stage)))
    end
    if now >= RuntimeLog.NextPulse then
        RuntimeLog.NextPulse = now + 2
        local memMB = "?"
        pcall(function()
            if type(gcinfo) == "function" then
                memMB = string.format("%.1f", gcinfo() / 1024)
            end
        end)
        RuntimeLog.Log("ALIVE", string.format(
            "frame=%d gap=%.3fs cost=%.3fs memMB=%s stage=%s phase=%s",
            RuntimeLog.FrameCount, frameGap, loopCost, memMB,
            tostring(RuntimeLog.Stage), tostring(RuntimeLog.MainPhase)))
    end
end)

-- Independent file pulse: if the main loop or client freezes, the last WATCH
-- line shows the main-loop phase and the time since the last heartbeat.
task.spawn(function()
    local lastMemAt = 0
    local memText = "?"
    while running and RuntimeLog.Watchdog do
        task.wait(0.25)
        if not running or not RuntimeLog.Watchdog then break end
        local watchNow = os.clock()
        if watchNow >= lastMemAt + 1 then
            lastMemAt = watchNow
            pcall(function()
                if type(gcinfo) == "function" then
                    memText = string.format("%.1f", gcinfo() / 1024)
                end
            end)
        end
        RuntimeLog.Log("WATCH", string.format(
            "frame=%d phase=%s beatAge=%.3fs memMB=%s stage=%s",
            RuntimeLog.FrameCount or 0, tostring(RuntimeLog.MainPhase or "?"),
            watchNow - (RuntimeLog.MainBeatAt or watchNow), memText, tostring(RuntimeLog.Stage)))
    end
end)

Loader.Step(96, "Warming up Main loop...")
Loader.Finish(gui)
RuntimeLog.Log("DONE", "Loader.Finish returned; window enabled")

_G.__AutoParryScratchV2 = {
    Connections = connections,
    Config = Config,
    Stop = function()
        RuntimeLog.Log("STOP", "Stop BEGIN")
        running = false
        pcall(function() if Loader and Loader.Destroy then Loader.Destroy() end end)
        pcall(function() if freezeReset then freezeReset() end end)
        pcall(function() if noclipReset then noclipReset() end end)
        pcall(function() if walkSpeedReset then walkSpeedReset() end end)
        pcall(function() if autoWalkReset then autoWalkReset() end end)
        pcall(function() if yLockReset then yLockReset() end end)
        pcall(function() if nameTagsReset then nameTagsReset() end end)
        pcall(function() if followReset then followReset() end end)
        pcall(function() if resetParryState then resetParryState() end end)
        pcall(restoreCameraInput)
        activePosition = nil
        pcall(function()
            if extraHooks.parryRingCleanup then extraHooks.parryRingCleanup() end
        end)
        pcall(function()
            if extraHooks.autoCurveCleanup then extraHooks.autoCurveCleanup() end
        end)
        pcall(function()
            if disable3DApply then disable3DApply(false) end
        end)
        pcall(function()
            if type(hookShared) == "table" and hookShared.Handler == handleBallState then
                hookShared.Handler = nil
            end
        end)
        table.clear(entries)
        for _, connection in ipairs(connections) do
            pcall(function() connection:Disconnect() end)
        end
        table.clear(connections)
        if gui then pcall(function() gui:Destroy() end) end
        RuntimeLog.Log("STOP", "Stop END")
    end,
}

pcall(function() _G.__CBNRuntimeLog = RuntimeLog end)
RuntimeLog.Log("DONE", "startup complete; log=" .. tostring(RuntimeLog.Path))
pcall(function() print("[CBN-LOG] saved " .. tostring(RuntimeLog.Path)) end)
