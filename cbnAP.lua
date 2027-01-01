--[[
    autoparry_scratchV2.lua
    CBN - compact DeathBall utility suite.

    Combat
      * Auto Parry (reference engine)
      * Parry distance, Blatant, Auto Curve
    Player
      * Auto Ready, Freeze, Phase (stable pass-through; Mode: All / Walls / Ground / Off)
    Movement
      * Auto Walk, Walk Speed (reset-proof), Y Lock
    Other
      * Name Tags, Players, Saved Positions

    The CBN launcher is draggable and toggles the window. Only the header
    grip drags the window; every page and tab list scrolls with touch.

    Runtime log:
      * Fixed file: CBN_RuntimeLog_oldap_AutoRejoin_FollowBall.txt
      * Rewritten from the start on every script execution.
      * Logs detailed runtime only during the first 10 seconds.
]]

--==== Runtime log (detailed, first 10 seconds only) ====--
-- Global (not local) to keep the main chunk under Luau's 200 local-register limit.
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
    RuntimeLog.Path = "CBN_RuntimeLog_oldap_AutoRejoin_FollowBall.txt"
    RuntimeLog.Start = os.clock()
    RuntimeLog.Limit = 10
    RuntimeLog.Enabled = true
    RuntimeLog.Full = ""
    RuntimeLog.NewCount = 0
    RuntimeLog.Stage = "boot"
    RuntimeLog.MainPhase = "starting"
    RuntimeLog.FrameCount = 0
    RuntimeLog.LastMainBeat = RuntimeLog.Start
    RuntimeLog.WriteFn = writeFn
    RuntimeLog.AppendFn = appendFn
    RuntimeLog.Seeded = false

    local header = string.format(
        "-- CBN runtime log | script=oldap_AutoRejoin_FollowBall | place=%s | job=%s | start=%s | rewrite-each-run | window=%ss\n",
        tostring(game.PlaceId or 0), tostring(game.JobId or ""), stamp,
        tostring(RuntimeLog.Limit))
    RuntimeLog.Full = header
    if writeFn then
        local ok = pcall(writeFn, RuntimeLog.Path, header)
        RuntimeLog.Seeded = ok
        if not ok then RuntimeLog.WriteFn = nil end
    end
    if not RuntimeLog.Seeded and appendFn then
        local ok = pcall(appendFn, RuntimeLog.Path, "\n" .. header)
        RuntimeLog.Seeded = ok
        if not ok then RuntimeLog.AppendFn = nil end
    end

    function RuntimeLog.Log(tag, message)
        if not RuntimeLog.Enabled then return end
        local elapsed = os.clock() - RuntimeLog.Start
        if elapsed >= RuntimeLog.Limit then
            RuntimeLog.Enabled = false
            return
        end
        local line = string.format("[%8.3f] %-11s | %s",
            elapsed, tostring(tag or "LOG"), tostring(message or ""))
        RuntimeLog.Full = RuntimeLog.Full .. line .. "\n"
        local written = false
        if RuntimeLog.Seeded and RuntimeLog.AppendFn then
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
        RuntimeLog.Log("ERROR", tostring(tag) .. ": " .. tostring(err))
    end

    function RuntimeLog.Snapshot(label)
        if not RuntimeLog.Enabled then return end
        local mem = "?"
        pcall(function()
            if type(gcinfo) == "function" then mem = tostring(gcinfo()) end
        end)
        RuntimeLog.Log("SNAPSHOT", string.format(
            "%s stage=%s phase=%s frame=%d entries=%s hook=%s memKB=%s",
            tostring(label or ""), tostring(RuntimeLog.Stage),
            tostring(RuntimeLog.MainPhase), RuntimeLog.FrameCount or 0,
            tostring(RuntimeLog.EntryCount or "?"),
            tostring(RuntimeLog.HookInstalled or "?"), mem))
    end
end
RuntimeLog.Log("BOOT", "chunk started; log=" .. tostring(RuntimeLog.Path)
    .. " limit=" .. tostring(RuntimeLog.Limit) .. "s")
RuntimeLog.Log("BOOT", "thread=" .. tostring(coroutine.running())
    .. " place=" .. tostring(game.PlaceId) .. " job=" .. tostring(game.JobId))

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
RuntimeLog.Log("BOOT", "services ready")
pcall(function() RuntimeLog.Log("ENV", "executor=" .. tostring(identifyexecutor())) end)
pcall(function()
    RuntimeLog.Log("ENV", "platform=" .. tostring(UserInputService:GetPlatform()))
end)
pcall(function()
    RuntimeLog.Log("ENV", "touch=" .. tostring(UserInputService.TouchEnabled)
        .. " mouse=" .. tostring(UserInputService.MouseEnabled))
end)

RuntimeLog.Log("BOOT", "waiting for LocalPlayer")
local waitStart = os.clock()
local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    task.wait(0.1)
    LocalPlayer = Players.LocalPlayer
end
RuntimeLog.Log("BOOT", string.format("LocalPlayer ready in %.3fs name=%s userId=%s",
    os.clock() - waitStart, tostring(LocalPlayer and LocalPlayer.Name),
    tostring(LocalPlayer and LocalPlayer.UserId)))
if not game:IsLoaded() then
    RuntimeLog.Log("BOOT", "waiting for game.Loaded")
    waitStart = os.clock()
    game.Loaded:Wait()
    RuntimeLog.Log("BOOT", string.format("game.Loaded fired after %.3fs", os.clock() - waitStart))
else
    RuntimeLog.Log("BOOT", "game already loaded")
end

--==== Lifecycle ====--
local previous = _G.__AutoParryScratchV2
RuntimeLog.Log("LIFE", "previous instance type=" .. type(previous))
if type(previous) == "table" and type(previous.Stop) == "function" then
    local stopStart = os.clock()
    RuntimeLog.Log("LIFE", "previous.Stop BEGIN")
    local okStop, stopErr = pcall(previous.Stop)
    RuntimeLog.Log("LIFE", string.format("previous.Stop END ok=%s err=%s cost=%.3fs",
        tostring(okStop), tostring(stopErr), os.clock() - stopStart))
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
RuntimeLog.Log("GAME", "players=" .. tostring(#Players:GetPlayers())
    .. " hasCharacter=" .. tostring(LocalPlayer and LocalPlayer.Character ~= nil))
connect(LocalPlayer.CharacterAdded, function(ch)
    RuntimeLog.Log("GAME", "CharacterAdded " .. tostring(ch and ch.Name))
end)
connect(Players.PlayerAdded, function(plr)
    RuntimeLog.Log("GAME", "PlayerAdded " .. tostring(plr and plr.Name))
end)
connect(Players.PlayerRemoving, function(plr)
    RuntimeLog.Log("GAME", "PlayerRemoving " .. tostring(plr and plr.Name))
end)

--==== Hardcoded AutoSpam / Clash settings (ported from basicAP.lua) ====--
-- These are intentionally not exposed in the UI.
local AUTO_SPAM_ENABLED = true
local AUTO_SPAM_RATE = 0.0
local AUTO_SPAM_MIN_CLICK_INTERVAL = 0.04
local AUTO_SPAM_RANGE = 12
local AUTO_SPAM_USE_CURVE_GUARD = true
local CLASH_SPAM_ENABLED = true
local CLASH_RADIUS = 13.5
local CLASH_HOLD = 0.85

--==== Config defaults ====--
local Config
local Persistence
do
local CONFIG_UNSET = {}
local CONFIG_DEFAULTS = {
    AutoParry = true,
    ParryDistance = 14, -- studs, whole numbers
    Blatant = false,

    AutoCurve = false,
    AutoCurveMode = "random", -- random | nearest | farthest | randomplayer | up | nearestup
    AutoCurveGrace = 0.3,
    AutoCurvePitchMin = 6,
    AutoCurvePitchMax = 62,

    CloseRangeThreshold = 14,
    CooldownAware = true,

    AutoReady = false,
    ReadyPosition = Vector3.new(568.2, 284.7, -784.5),
    ReadyRate = 0.1,
    AutoReadyClamp = 1e6,

    AutoWalk = false,
    FollowBall = false,
    WalkSpeedOn = false,
    WalkSpeed = 26,
    YLock = false,
    YTarget = CONFIG_UNSET, -- CONFIG_UNSET means nil (AUTO)

    Freeze = false,
    Noclip = false,
    NoclipMode = "Both", -- Both | Walls | Ground | None (Phase pass-through)
    AutoRejoin = true,
    AutoRejoinMode = "new", -- exact | new
    AutoRejoinServerList = "ingame", -- ingame | public (New mode only)
    AutoRejoinDelayOn = true, -- wait before activating AutoRejoin
    AutoRejoinHours = 1,
    AutoRejoinMinutes = 15,
    AutoRejoinSeconds = 0,
    AutoRejoinLatencyOn = true, -- rejoin when server latency stays too high
    AutoRejoinMaxLatency = 200, -- ms; rejoin after 60s at or above this value
    AutoRejoinMinPlayersOn = true, -- rejoin when other players drop below the minimum
    AutoRejoinMinPlayers = 3, -- 1..10, excludes the local player
    AutoRejoinMinWinsOn = true, -- rejoin when another player has enough wins
    AutoRejoinMinWins = 1500, -- minimum wins, excludes the local player
    NameTags = false,

    -- Session-only values: never written to the settings file.
    FollowEnabled = false,
    FollowUserId = CONFIG_UNSET,
}

local CONFIG_PERSIST_EXCLUDE = {
    FollowEnabled = true,
    FollowUserId = true,
}

local CONFIG_CHOICES = {
    AutoCurveMode = {
        random = true, nearest = true, farthest = true,
        randomplayer = true, up = true, nearestup = true,
    },
    NoclipMode = { Both = true, Walls = true, Ground = true, None = true },
    AutoRejoinMode = { exact = true, new = true },
    AutoRejoinServerList = { ingame = true, public = true },
}

local CONFIG_NUMBER_RULES = {
    ParryDistance = { min = 4, max = 40, int = true },
    AutoCurveGrace = { min = 0, max = 5 },
    AutoCurvePitchMin = { min = 0, max = 89 },
    AutoCurvePitchMax = { min = 0, max = 89 },
    CloseRangeThreshold = { min = 1, max = 100 },
    ReadyRate = { min = 0.01, max = 5 },
    AutoReadyClamp = { min = 1, max = 1e9 },
    WalkSpeed = { min = 1, max = 500, int = true },
    YTarget = { min = -1000, max = 5000, int = true },
    AutoRejoinHours = { min = 0, max = 999, int = true },
    AutoRejoinMinutes = { min = 0, max = 999, int = true },
    AutoRejoinSeconds = { min = 0, max = 999, int = true },
    AutoRejoinMaxLatency = { min = 0, max = 999999999, int = true },
    AutoRejoinMinPlayers = { min = 1, max = 10, int = true },
    AutoRejoinMinWins = { min = 1, max = 999999, int = true },
}

--==== Device settings persistence ====--
-- Settings are stored as JSON in the executor's workspace folder and loaded
-- before the UI is built, so every control starts with the last used value.
Persistence = {
    Path = "CBN_Settings_oldap_AutoRejoin_FollowBall_basicAP_Spam.txt",
    Paused = false,
    Available = false,
    Dirty = false,
    Scheduled = false,
    LastSaveAt = -math.huge,
    Backing = {},
    WriteFn = nil,
    ReadFn = nil,
    SaveLogged = false,
}

do
    local function findExecutorFn(...)
        local names = { ... }
        local env = nil
        pcall(function()
            env = (type(getgenv) == "function" and getgenv()) or nil
        end)
        for _, name in ipairs(names) do
            local fn
            if type(env) == "table" then
                pcall(function() fn = env[name] end)
            end
            if type(fn) ~= "function" then
                pcall(function() fn = _G[name] end)
            end
            if type(fn) == "function" then return fn end
            pcall(function()
                local fenv = getfenv and getfenv(0) or nil
                if type(fenv) == "table" then fn = fenv[name] end
            end)
            if type(fn) == "function" then return fn end
        end
        return nil
    end

    local directWrite, directRead
    pcall(function() directWrite = writefile end)
    pcall(function() directRead = readfile end)
    Persistence.WriteFn = type(directWrite) == "function" and directWrite
        or findExecutorFn("writefile", "write_file")
    Persistence.ReadFn = type(directRead) == "function" and directRead
        or findExecutorFn("readfile", "read_file")
    Persistence.Available = type(Persistence.WriteFn) == "function"
        and type(Persistence.ReadFn) == "function"

    local jsonService = nil
    pcall(function() jsonService = game:GetService("HttpService") end)

    local function jsonEncode(value)
        if not jsonService then return nil end
        local ok, encoded = pcall(function()
            return jsonService:JSONEncode(value)
        end)
        if ok and type(encoded) == "string" then return encoded end
        return nil
    end

    local function jsonDecode(text)
        if not jsonService then return nil end
        local ok, decoded = pcall(function()
            return jsonService:JSONDecode(text)
        end)
        if ok and type(decoded) == "table" then return decoded end
        return nil
    end

    local function encodeStored(value)
        local kind = type(value)
        if kind == "boolean" or kind == "string" then
            return value, true
        end
        if kind == "number" then
            if value ~= value or value == math.huge or value == -math.huge then
                return nil, false
            end
            return value, true
        end
        if typeof(value) == "Vector3" then
            local x, y, z = value.X, value.Y, value.Z
            if x ~= x or y ~= y or z ~= z
                or x == math.huge or x == -math.huge
                or y == math.huge or y == -math.huge
                or z == math.huge or z == -math.huge then
                return nil, false
            end
            return { __vector3 = { x = x, y = y, z = z } }, true
        end
        return nil, false
    end

    local function decodeStored(value)
        if type(value) == "table" then
            local vec = rawget(value, "__vector3")
            if type(vec) == "table" then
                local x, y, z = vec.x, vec.y, vec.z
                if type(x) == "number" and type(y) == "number" and type(z) == "number"
                    and x == x and y == y and z == z
                    and x ~= math.huge and x ~= -math.huge
                    and y ~= math.huge and y ~= -math.huge
                    and z ~= math.huge and z ~= -math.huge then
                    return Vector3.new(x, y, z), true
                end
            end
            return nil, false
        end
        return value, true
    end

    function Persistence.SaveNow()
        if Persistence.Paused or not Persistence.Available then return false end
        local stored = {}
        for key, value in pairs(Persistence.Backing) do
            if not CONFIG_PERSIST_EXCLUDE[key] and value ~= nil then
                local encoded, okEncode = encodeStored(value)
                if okEncode then stored[key] = encoded end
            end
        end
        local text = jsonEncode({ version = 1, settings = stored })
        if not text then return false end
        local okWrite, writeErr = pcall(Persistence.WriteFn, Persistence.Path, text)
        Persistence.Dirty = false
        Persistence.LastSaveAt = os.clock()
        if not okWrite then
            RuntimeLog.Log("SETTINGS", "save failed: " .. tostring(writeErr))
            return false
        end
        if not Persistence.SaveLogged then
            Persistence.SaveLogged = true
            RuntimeLog.Log("SETTINGS", "saving to " .. tostring(Persistence.Path))
        end
        return true
    end

    function Persistence.ScheduleSave()
        if Persistence.Paused or not Persistence.Available then return end
        Persistence.Dirty = true
        if Persistence.Scheduled then return end
        -- Save the first change immediately, then debounce rapid slider drags.
        local wait = 0.15 - (os.clock() - Persistence.LastSaveAt)
        if wait <= 0 then
            Persistence.SaveNow()
            return
        end
        Persistence.Scheduled = true
        task.delay(wait, function()
            Persistence.Scheduled = false
            if Persistence.Dirty and not Persistence.Paused then
                Persistence.SaveNow()
            end
        end)
    end

    function Persistence.Flush()
        if Persistence.Dirty and not Persistence.Paused then
            return Persistence.SaveNow()
        end
        return true
    end

    function Persistence.ReadStored()
        if not Persistence.Available then return nil, "no file io" end
        local okRead, text = pcall(Persistence.ReadFn, Persistence.Path)
        if not okRead then return nil, tostring(text) end
        if type(text) ~= "string" or text == "" then return nil, "missing" end
        local decoded = jsonDecode(text)
        if type(decoded) ~= "table" or type(decoded.settings) ~= "table" then
            return nil, "invalid"
        end
        return decoded.settings
    end

    local function validateSetting(key, raw)
        local default = CONFIG_DEFAULTS[key]
        local value, decodedOk = decodeStored(raw)
        if not decodedOk then return false, nil end

        local choices = CONFIG_CHOICES[key]
        if choices then
            local kind = type(value)
            if (kind == "string" or kind == "number") and choices[value] then
                return true, value
            end
            return false, nil
        end

        if default == CONFIG_UNSET then
            if type(value) ~= "number" or value ~= value
                or value == math.huge or value == -math.huge then
                return false, nil
            end
            local rule = CONFIG_NUMBER_RULES[key]
            if rule then
                value = math.clamp(value, rule.min, rule.max)
                if rule.int then value = math.floor(value + 0.5) end
            end
            return true, value
        end

        local defaultKind = type(default)
        if defaultKind == "boolean" then
            if type(value) == "boolean" then return true, value end
            return false, nil
        end
        if defaultKind == "number" then
            if type(value) ~= "number" or value ~= value
                or value == math.huge or value == -math.huge then
                return false, nil
            end
            local rule = CONFIG_NUMBER_RULES[key]
            if rule then
                value = math.clamp(value, rule.min, rule.max)
                if rule.int then value = math.floor(value + 0.5) end
            end
            return true, value
        end
        if defaultKind == "string" then
            if type(value) == "string" and #value <= 128 then
                return true, value
            end
            return false, nil
        end
        if typeof(default) == "Vector3" then
            if typeof(value) == "Vector3" then
                local x, y, z = value.X, value.Y, value.Z
                if x == x and y == y and z == z
                    and x ~= math.huge and x ~= -math.huge
                    and y ~= math.huge and y ~= -math.huge
                    and z ~= math.huge and z ~= -math.huge then
                    return true, value
                end
            end
            return false, nil
        end
        return false, nil
    end

    local rawStore = {}
    for key, default in pairs(CONFIG_DEFAULTS) do
        if default ~= CONFIG_UNSET then rawStore[key] = default end
    end

    local loadedCount = 0
    local stored, loadStatus = Persistence.ReadStored()
    if stored then
        loadStatus = "ok"
        for key, _ in pairs(CONFIG_DEFAULTS) do
            if not CONFIG_PERSIST_EXCLUDE[key] then
                local raw = stored[key]
                if raw ~= nil then
                    local okValue, value = validateSetting(key, raw)
                    if okValue then
                        rawStore[key] = value
                        loadedCount = loadedCount + 1
                    end
                end
            end
        end
    end
    if rawStore.NoclipMode == "None" then
        rawStore.Noclip = false
    end

    Persistence.Backing = rawStore
    RuntimeLog.Log("SETTINGS", string.format(
        "path=%s available=%s loaded=%d status=%s",
        tostring(Persistence.Path), tostring(Persistence.Available),
        loadedCount, tostring(loadStatus)))

    -- Proxy table: reads/writes go to rawStore and every user-visible Config
    -- change triggers the debounced save automatically.
    local ConfigProxy = {}
    setmetatable(ConfigProxy, {
        __index = function(_, key)
            return rawStore[key]
        end,
        __newindex = function(_, key, value)
            rawStore[key] = value
            if not CONFIG_PERSIST_EXCLUDE[key] then
                Persistence.ScheduleSave()
            end
        end,
    })
    Config = ConfigProxy
end
end

RuntimeLog.Log("CONFIG", "AutoParry=" .. tostring(Config.AutoParry)
    .. " Distance=" .. tostring(Config.ParryDistance)
    .. " ClashSpam=" .. tostring(CLASH_SPAM_ENABLED)
    .. " AutoSpam=" .. tostring(AUTO_SPAM_ENABLED)
    .. " AutoCurve=" .. tostring(Config.AutoCurve)
    .. " AutoReady=" .. tostring(Config.AutoReady)
    .. " AutoWalk=" .. tostring(Config.AutoWalk)
    .. " FollowBall=" .. tostring(Config.FollowBall)
    .. " WalkSpeedOn=" .. tostring(Config.WalkSpeedOn)
    .. " WalkSpeed=" .. tostring(Config.WalkSpeed)
    .. " Freeze=" .. tostring(Config.Freeze)
    .. " Noclip=" .. tostring(Config.Noclip)
    .. " AutoRejoin=" .. tostring(Config.AutoRejoin)
    .. " AutoRejoinMode=" .. tostring(Config.AutoRejoinMode)
    .. " AutoRejoinServerList=" .. tostring(Config.AutoRejoinServerList)
    .. " NameTags=" .. tostring(Config.NameTags))

local SLIDER_MIN = 4
local SLIDER_MAX = 40

-- Filled in by the engine / utility sections below. The UI only calls them.
local blatantReset = nil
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
local nameTagsReset = nil
local followReset = nil
local autoRejoinForce = nil
local refreshPlayersUI = nil
local refreshPositionsUI = nil
local savedPositions = {}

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
    RuntimeLog.NewCount = (RuntimeLog.NewCount or 0) + 1
    if RuntimeLog.Enabled and RuntimeLog.NewCount % 100 == 0 then
        RuntimeLog.Log("INSTANCE", "count=" .. tostring(RuntimeLog.NewCount)
            .. " last=" .. tostring(class) .. " stage=" .. tostring(RuntimeLog.Stage))
    end
    for k, v in pairs(props) do
        obj[k] = v
    end
    if parent then
        obj.Parent = parent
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
local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
if not playerGui then
    playerGui = LocalPlayer:WaitForChild("PlayerGui", 10)
end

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
            RuntimeLog.Log("STEP", "SKIPPED (not running): " .. tostring(message))
            return
        end
        local stepStart = os.clock()
        currentStage = math.min(currentStage + 1, TOTAL_STAGES)
        pct = math.clamp(pct or 0, 0, 100)
        statusLabel.Text = message or "Loading..."
        pctLabel.Text = tostring(math.floor(pct)) .. "%"
        stageCountLabel.Text = tostring(currentStage) .. " / " .. tostring(TOTAL_STAGES)
        RuntimeLog.Stage = tostring(message or "Loading...")
        RuntimeLog.Log("STEP", string.format("BEGIN #%d/%d pct=%d message=%s instances=%d",
            currentStage, TOTAL_STAGES, math.floor(pct), tostring(message),
            RuntimeLog.NewCount or 0))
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
        RuntimeLog.Log("STEP", string.format("END   #%d/%d message=%s wait=%.3fs total=%.3fs",
            currentStage, TOTAL_STAGES, tostring(message),
            os.clock() - stepStart, os.clock() - stepStart))
    end

    function Loader.Finish(targetGui)
        RuntimeLog.Log("LOADER", "Finish BEGIN")
        if not running then
            RuntimeLog.Log("LOADER", "Finish skipped (not running)")
            pcall(function() loaderGui:Destroy() end)
            return
        end
        statusLabel.Text = "Ready!"
        pctLabel.Text = "100%"
        stageCountLabel.Text = tostring(TOTAL_STAGES) .. " / " .. tostring(TOTAL_STAGES)
        pcall(function()
            tween(fill, 0.16, { Size = UDim2.new(1, 0, 1, 0) })
        end)
        task.wait(math.max(0.18, LOADER_DELAY))
        RuntimeLog.Log("LOADER", "Finish first wait done; showing window")
        if targetGui then
            targetGui.Enabled = true
        end
        pcall(function()
            tween(card, 0.16, { Size = UDim2.fromOffset(230, 84), BackgroundTransparency = 0.2 })
        end)
        task.wait(0.16)
        pcall(function() loaderGui:Destroy() end)
        RuntimeLog.Stage = "running"
        RuntimeLog.Log("LOADER", "Finish END; instances=" .. tostring(RuntimeLog.NewCount or 0))
    end

    function Loader.Destroy()
        pcall(function() loaderGui:Destroy() end)
    end
end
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
        set(not state)
        if onChanged then onChanged(state) end
    end)

    set(state)
    return pill, set
end

local function makeModule(parent, order, title, options)
    options = options or {}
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

    function module:resize()
        if not self.Open then return end
        local height = inner.AbsoluteSize.Y
        if height <= 0 then
            if self.ResizeTries >= 6 then return end
            self.ResizeTries = self.ResizeTries + 1
            task.defer(function()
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

    -- Dropdowns expand inside Inner, so keep the module panel height synced
    -- with Inner's real height. Without this, open option lists get clipped.
    inner:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
        if module.Open then module:resize() end
    end)

    if options.defaultOpen then
        task.defer(function() module:setOpen(true) end)
    end

    return module
end

local function makeSimpleToggle(parent, order, title, key, onToggle)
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
        set(on)
        setPill(on)
        if onChanged then onChanged(on) end
    end)

    return row, setPill
end

local function makeSegmentedRow(parent, order, label, options, get, set, width)
    local row = new("Frame", {
        Name = label,
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, 23),
        BackgroundColor3 = Theme.row,
        BorderSizePixel = 0,
    }, parent)
    round(row, 5)

    local count = #options
    local groupWidth = width or 64

    new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(7, 0),
        Size = UDim2.new(1, -(groupWidth + 14), 1, 0),
        Font = Enum.Font.Gotham,
        Text = label,
        TextSize = 9,
        TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local group = new("Frame", {
        Position = UDim2.new(1, -groupWidth - 5, 0.5, -8),
        Size = UDim2.fromOffset(groupWidth, 16),
        BackgroundTransparency = 1,
    }, row)
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 2),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, group)

    local buttons = {}
    local function refresh()
        local current = get()
        for _, option in ipairs(options) do
            local button = buttons[option.value]
            if button then
                local on = current == option.value
                button.BackgroundColor3 = on and Theme.accent or Theme.off
                button.TextColor3 = on and Theme.bg or Theme.text
            end
        end
    end

    for index, option in ipairs(options) do
        local button = new("TextButton", {
            LayoutOrder = index,
            Size = UDim2.new(1 / count, -2, 1, 0),
            BackgroundColor3 = Theme.off,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = option.label,
            Font = Enum.Font.GothamBold,
            TextSize = 8,
            TextColor3 = Theme.text,
        }, group)
        round(button, 4)
        buttons[option.value] = button
        connect(button.MouseButton1Click, function()
            set(option.value)
            refresh()
        end)
    end

    refresh()
    return row, refresh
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
                while holding and running do
                    onStep(direction)
                    refresh()
                    task.wait(0.06)
                end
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
            sliderDragging = false
            content.ScrollingEnabled = true
        end
    end)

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

Loader.Step(38, "Loading Combat & Auto Parry UI...")

--==== Combat ====--
local autoParryModule = makeModule(combatPage, 1, "Auto Parry", {
    toggleKey = "AutoParry",
    onToggle = function(on)
        if not on and resetParryState then resetParryState() end
    end,
})

makeSliderRow(autoParryModule.Inner, 2)

makeToggleRow(autoParryModule.Inner, 3, "Blatant", function()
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

makeToggleRow(autoParryModule.Inner, 4, "Auto Curve", function()
    return Config.AutoCurve
end, function(on)
    Config.AutoCurve = on
end, function(on)
    if on and autoCurveEnable then autoCurveEnable() end
    syncCurveMode()
end)

curveModeRow = makeDropdownRow(autoParryModule.Inner, 5, "Curve Aim", {
    { value = "random", label = "RANDOM" },
    { value = "nearest", label = "NEAREST PLAYER" },
    { value = "farthest", label = "FARTHEST PLAYER" },
    { value = "randomplayer", label = "RANDOM PLAYER" },
    { value = "up", label = "UP" },
    { value = "nearestup", label = "NEAREST PLAYER + UP" },
}, function()
    return Config.AutoCurveMode
end, function(value)
    Config.AutoCurveMode = value
end, {
    triggerWidth = 126,
    itemHeight = 21,
    format = function(value)
        if value == "nearest" then return "NEAREST PLAYER" end
        if value == "farthest" then return "FARTHEST PLAYER" end
        if value == "randomplayer" then return "RANDOM PLAYER" end
        if value == "nearestup" then return "NEAREST PLAYER + UP" end
        return string.upper(tostring(value or ""))
    end,
})
curveModeRow.Visible = Config.AutoCurve

-- Clash Spam and Hold are hardcoded in this version (no UI rows).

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
    -- Phase (formerly Noclip): the pill is the master switch and the dropdown
    -- picks the pass-through mode.
    local noclipModeRefresh = function() end
    local noclipStatusRefresh = function() end

    local noclipModule = makeModule(playerPage, 3, "Phase", {
        toggleKey = "Noclip",
        defaultOpen = false, -- opened cleanly when Player tab becomes visible
        onToggle = function(on)
            if on then
                -- NONE is not a live mode: flipping the switch on falls back to
                -- the full pass-through mode.
                if Config.NoclipMode == "None" then
                    Config.NoclipMode = "Both"
                    noclipModeRefresh()
                end
            elseif noclipReset then
                noclipReset()
            end
            if noclipStatusRefresh then noclipStatusRefresh() end
        end,
    })

    -- Small header chip: the applied phase at a glance ("WALLS", "GROUND", ...).
    local noclipChip = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -78, 0, 0),
        Size = UDim2.fromOffset(38, 25),
        Font = Enum.Font.GothamBold,
        Text = "OFF",
        TextSize = 7,
        TextColor3 = Theme.muted,
        TextXAlignment = Enum.TextXAlignment.Right,
        ZIndex = 3,
    }, noclipModule.Header)

    noclipStatusRefresh = function()
        local mode = "None"
        if Config.Noclip then
            local selected = Config.NoclipMode
            if selected == "Walls" or selected == "Ground" or selected == "Both" then
                mode = selected
            end
        end
        if mode == "None" then
            noclipChip.Text = "OFF"
            tween(noclipChip, 0.18, { TextColor3 = Theme.muted })
        else
            noclipChip.Text = string.upper(mode)
            tween(noclipChip, 0.18, { TextColor3 = Theme.accent })
        end
    end

    local function onNoclipModeSelected(value)
        Config.NoclipMode = value
        if value == "None" then
            -- Picking NONE is the dbTools way of switching phase off, so mirror
            -- it on the master pill and restore collisions immediately.
            Config.Noclip = false
            noclipModule.SetPill(false)
            if noclipReset then noclipReset() end
        end
        noclipModeRefresh()
        noclipStatusRefresh()
    end

    local _, modeRefresh = makeDropdownRow(
        noclipModule.Inner,
        1,
        "Mode",
        {
            { value = "Both", label = "ALL", hint = "Walls, entities, everything" },
            { value = "Walls", label = "WALLS", hint = "Walls and entities" },
            { value = "Ground", label = "GROUND", hint = "Floor and terrain" },
            { value = "None", label = "OFF", hint = "Restore collisions" },
        },
        function()
            return Config.NoclipMode
        end,
        onNoclipModeSelected,
        { triggerWidth = 62, itemHeight = 28 }
    )
    noclipModeRefresh = modeRefresh

    noclipModeRefresh()
    noclipStatusRefresh()

    if tabs and tabs.Player then
        tabs.Player.OnShow = function()
            if not noclipModule.Open then
                noclipModule:setOpen(true)
            else
                task.defer(function() noclipModule:resize() end)
            end
        end
    end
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

    local function makeRejoinSection(order, title)
        local section = new("Frame", {
            Name = "Section_" .. title,
            LayoutOrder = order,
            Size = UDim2.new(1, 0, 0, 18),
            BackgroundColor3 = Theme.header,
            BorderSizePixel = 0,
        }, rejoinModule.Inner)
        round(section, 4)
        new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(7, 0),
            Size = UDim2.new(1, -14, 1, 0),
            Font = Enum.Font.GothamBold,
            Text = title,
            TextSize = 8,
            TextColor3 = Theme.accent,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, section)
        return section
    end

    local function makeRejoinOnOff(order, label, get, set, onChanged, opts)
        opts = opts or {}
        opts.triggerWidth = opts.triggerWidth or 52
        opts.itemHeight = opts.itemHeight or 22
        opts.format = function(value)
            return value and "ON" or "OFF"
        end
        return makeDropdownRow(rejoinModule.Inner, order, label, {
            { value = false, label = "OFF" },
            { value = true, label = "ON" },
        }, function()
            return get() == true
        end, function(value)
            set(value == true)
            if onChanged then onChanged(value == true) end
        end, opts)
    end

    -- Activate after duration: when ON, AutoRejoin starts a countdown as soon
    -- as AutoRejoin is enabled. When the countdown ends, the selected mode
    -- (Exact or New server) runs.
    local delayRows = {}
    local minPlayerRow = nil
    local minWinRow = nil
    local latencyRow = nil
    local latencyHint = nil
    local sourceSection = nil
    local sourceRow = nil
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
        if latencyRow then
            latencyRow.Visible = Config.AutoRejoinLatencyOn == true
        end
        if latencyHint then
            latencyHint.Visible = Config.AutoRejoinLatencyOn == true
        end
        local showSource = Config.AutoRejoinMode == "new"
        if sourceSection then sourceSection.Visible = showSource end
        if sourceRow then sourceRow.Visible = showSource end
        rejoinModule:resize()
    end

    makeRejoinSection(1, "SERVER")
    makeDropdownRow(rejoinModule.Inner, 2, "Mode", {
        { value = "exact", label = "EXACT SERVER", short = "EXACT" },
        { value = "new", label = "NEW SERVER", short = "NEW" },
    }, function()
        return Config.AutoRejoinMode
    end, function(value)
        Config.AutoRejoinMode = value
        syncRejoinRows()
    end, {
        triggerWidth = 64,
        itemHeight = 22,
        format = function(_, option)
            return option and option.short or "EXACT"
        end,
    })

    -- Server list source for New mode: the game's own list or the public
    -- fallback list. Only shown when Mode is NEW SERVER.
    sourceSection = makeRejoinSection(3, "NEW SERVER LIST")
    sourceRow = makeDropdownRow(rejoinModule.Inner, 4, "Server list", {
        { value = "ingame", label = "IN-GAME LIST", short = "IN-GAME" },
        { value = "public", label = "PUBLIC FALLBACK", short = "PUBLIC" },
    }, function()
        return Config.AutoRejoinServerList
    end, function(value)
        Config.AutoRejoinServerList = value
    end, {
        triggerWidth = 64,
        itemHeight = 22,
        format = function(_, option)
            return option and option.short or "IN-GAME"
        end,
    })

    makeRejoinSection(5, "ACTIVATE AFTER DURATION")
    makeRejoinOnOff(6, "Activate after duration", function()
        return Config.AutoRejoinDelayOn == true
    end, function(value)
        Config.AutoRejoinDelayOn = value
    end, function(value)
        syncRejoinRows()
        if value and Config.AutoRejoin and autoRejoinForce then
            autoRejoinForce()
        end
    end, {
        rowHeight = 34,
        wrapLabel = true,
        labelSize = 8,
    })

    local function delayFieldChanged()
        if Config.AutoRejoin and Config.AutoRejoinDelayOn and autoRejoinForce then
            autoRejoinForce()
        end
    end

    delayRows[1] = makeNumberInputRow(rejoinModule.Inner, 7, "Hours:", function()
        return Config.AutoRejoinHours
    end, function(value)
        Config.AutoRejoinHours = value
    end, delayFieldChanged)
    delayRows[2] = makeNumberInputRow(rejoinModule.Inner, 8, "Minutes:", function()
        return Config.AutoRejoinMinutes
    end, function(value)
        Config.AutoRejoinMinutes = value
    end, delayFieldChanged)
    delayRows[3] = makeNumberInputRow(rejoinModule.Inner, 9, "Seconds:", function()
        return Config.AutoRejoinSeconds
    end, function(value)
        Config.AutoRejoinSeconds = value
    end, delayFieldChanged)

    makeRejoinSection(10, "REJOIN CONDITIONS (PRIORITY)")
    makeRejoinOnOff(11, "Player amount", function()
        return Config.AutoRejoinMinPlayersOn == true
    end, function(value)
        Config.AutoRejoinMinPlayersOn = value
    end, function()
        syncRejoinRows()
    end)

    minPlayerRow = makeSliderRow(rejoinModule.Inner, 12, {
        name = "MinimumPlayers",
        label = "Minimum player amount",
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

    makeRejoinOnOff(13, "Player wins", function()
        return Config.AutoRejoinMinWinsOn == true
    end, function(value)
        Config.AutoRejoinMinWinsOn = value
    end, function()
        syncRejoinRows()
    end)

    minWinRow = makeNumberInputRow(rejoinModule.Inner, 14, "Minimum wins", function()
        return math.clamp(math.floor(tonumber(Config.AutoRejoinMinWins) or 1500), 1, 999999)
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

    makeRejoinOnOff(15, "Latency (ms)", function()
        return Config.AutoRejoinLatencyOn == true
    end, function(value)
        Config.AutoRejoinLatencyOn = value
    end, function()
        syncRejoinRows()
    end)

    latencyRow = makeNumberInputRow(rejoinModule.Inner, 16, "Max latency (ms)", function()
        return math.clamp(math.floor(tonumber(Config.AutoRejoinMaxLatency) or 200), 0, 999999999)
    end, function(value)
        Config.AutoRejoinMaxLatency = math.clamp(math.floor(value), 0, 999999999)
    end, nil, {
        name = "MaximumLatency",
        wrapLabel = true,
        height = 38,
        labelSize = 8,
        boxWidth = 70,
        minValue = 0,
        maxValue = 999999999,
    })
    latencyHint = new("TextLabel", {
        Name = "LatencyHint",
        LayoutOrder = 17,
        Size = UDim2.new(1, 0, 0, 14),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = "60s above limit triggers rejoin.",
        TextSize = 8,
        TextColor3 = Theme.muted,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, rejoinModule.Inner)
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
    makeToggleRow(autoWalkModule.Inner, 1, "Follow Ball", function()
        return Config.FollowBall
    end, function(on)
        Config.FollowBall = on == true
    end)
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
    if not on and nameTagsReset then nameTagsReset() end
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

        local tp = new("TextButton", {
            Size = UDim2.fromOffset(30, 16),
            Position = UDim2.new(1, -55, 0.5, -8),
            BackgroundColor3 = Theme.on,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = "TP",
            Font = Enum.Font.GothamBold,
            TextSize = 8,
            TextColor3 = Theme.bg,
        }, row)
        round(tp, 3)
        connect(tp.MouseButton1Click, function()
            local root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if root then root.CFrame = saved.cf end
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
RuntimeLog.Log("SECTION", "Input/parry button setup begin")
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
RuntimeLog.Log("INPUT", "IS_TOUCH_DEVICE=" .. tostring(IS_TOUCH_DEVICE))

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
    if not best then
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
        local scanStart = os.clock()
        parryButton = scanParryButton()
        RuntimeLog.Log("INPUT", string.format("scanParryButton found=%s cost=%.4fs",
            tostring(parryButton and parryButton:GetFullName() or "nil"),
            os.clock() - scanStart))
    end
    if (not cdButton or not cdButton.Parent) and now >= cdButtonNextScan then
        cdButtonNextScan = now + 1.5
        local scanStart = os.clock()
        cdButton = scanCooldownButton()
        RuntimeLog.Log("INPUT", string.format("scanCooldownButton found=%s cost=%.4fs",
            tostring(cdButton and cdButton:GetFullName() or "nil"),
            os.clock() - scanStart))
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

--==== Detection core (self-contained, ported from the autoparry.lua logic) ====--
RuntimeLog.Log("SECTION", "Detection core begin")
local BALL_NAME = "Part"
local SAMPLE_COUNT = 10
local VELOCITY_WINDOW = 0.09
local MAX_BALL_SPEED = 12000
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
local entries = {}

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
        HookFirstSeen = nil,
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
RuntimeLog.Log("SECTION", "Ball module hook: begin")
local HOOK_KEY = "__AutoParryScratchV2_BallHook"
local hookShared = rawget(_G, HOOK_KEY)
if type(hookShared) ~= "table" then
    hookShared = { Handler = nil, Target = nil, Wrapper = nil }
    rawset(_G, HOOK_KEY, hookShared)
    RuntimeLog.Log("HOOK", "created shared hook table")
else
    RuntimeLog.Log("HOOK", "reusing shared hook table; installed="
        .. tostring(hookShared.Target ~= nil))
end

local function hookInstalled()
    local target = hookShared.Target
    return target ~= nil and hookShared.Wrapper ~= nil
        and target.Render == hookShared.Wrapper
end

-- Arceus X's debug.getupvalue is value-only (returns the value as the first
-- result), while standard Lua returns name, value. Normalize both forms.
local function findRenderTable(module)
    local function packResults(...)
        return { n = select("#", ...), ... }
    end

    local function readUpvalue(getUpvalue, fn, index)
        local r = packResults(pcall(getUpvalue, fn, index))
        if not r[1] then return false, nil, nil, r[2] end
        local first, second = r[2], r[3]
        if first == nil then return true, nil, nil, nil end
        if type(first) == "string" then
            return true, first, second, nil
        end
        if r.n >= 3 and second ~= nil then
            return true, tostring(first), second, nil
        end
        return true, "(unnamed)", first, nil
    end

    local function tableWithRender(t)
        if type(t) ~= "table" then return nil, nil end
        -- rawget avoids touching unknown metatables on game-owned tables.
        local ok, render = pcall(rawget, t, "Render")
        if ok and type(render) == "function" then return t, "self" end
        -- Fallback: one level inside the table, matching the original hook
        -- scanner (an upvalue container can hold the Render table as a child).
        local foundChild, foundKey = nil, nil
        pcall(function()
            for key, child in pairs(t) do
                if type(child) == "table" then
                    local okChild, childRender = pcall(rawget, child, "Render")
                    if okChild and type(childRender) == "function" then
                        foundChild, foundKey = child, key
                        return
                    end
                end
            end
        end)
        if foundChild then return foundChild, "child " .. tostring(foundKey) end
        return nil, nil
    end

    RuntimeLog.Log("HOOK", "findRenderTable BEGIN moduleType=" .. type(module))
    local own = tableWithRender(module)
    if own then
        RuntimeLog.Log("HOOK", "findRenderTable MATCH module table")
        return own
    end
    if type(module) ~= "function" then
        RuntimeLog.Log("HOOK", "findRenderTable module not table/function")
        return nil
    end

    -- Read upvalues one at a time with debug.getupvalue instead of
    -- debug.getupvalues + pairs. This is the method proven safe by
    -- CBN_HookProbeLog (candidate 1, upvalue 4 holds the Render table).
    local hasGetUpvalue, getUpvalue = pcall(function()
        return debug and debug.getupvalue
    end)
    if not hasGetUpvalue or type(getUpvalue) ~= "function" then
        RuntimeLog.Log("HOOK", "findRenderTable debug.getupvalue unavailable")
        return nil
    end

    for i = 1, 256 do
        RuntimeLog.Log("HOOK", "findRenderTable upvalue " .. i .. " read BEGIN")
        local okUp, upName, upValue, readErr = readUpvalue(getUpvalue, module, i)
        if not okUp then
            RuntimeLog.Log("HOOK", "findRenderTable upvalue " .. i
                .. " ERROR " .. tostring(readErr))
            break
        end
        if upName == nil then
            RuntimeLog.Log("HOOK", "findRenderTable upvalue scan END at " .. i)
            break
        end
        RuntimeLog.Log("HOOK", "findRenderTable upvalue " .. i
            .. " name=" .. tostring(upName) .. " type=" .. type(upValue))
        local target, how = tableWithRender(upValue)
        if target then
            RuntimeLog.Log("HOOK", "findRenderTable MATCH upvalue " .. i
                .. " (" .. tostring(upName) .. ") via " .. tostring(how))
            return target
        end
    end
    RuntimeLog.Log("HOOK", "findRenderTable scan exhausted")
    return nil
end

local function candidateBallModules()
    local scanStart = os.clock()
    local list, seen = {}, {}
    local function add(inst)
        if typeof(inst) ~= "Instance" then return end
        if seen[inst] then return end
        if not inst:IsA("ModuleScript") then return end
        if not string.match(inst.Name, "lBall") then return end
        seen[inst] = true
        list[#list + 1] = inst
    end
    local okReg, reg = pcall(getreg)
    RuntimeLog.Log("HOOK", "candidate scan BEGIN getregOk=" .. tostring(okReg)
        .. " regType=" .. type(reg))
    if okReg and type(reg) == "table" then
        local containerCount = 0
        for _, container in pairs(reg) do
            if type(container) == "table" then
                containerCount = containerCount + 1
                for _, item in pairs(container) do
                    if typeof(item) == "Instance" and not item.Parent then
                        add(item)
                    end
                end
            end
        end
        RuntimeLog.Log("HOOK", "candidate scan getreg containers=" .. containerCount
            .. " found=" .. #list .. " cost=" .. string.format("%.4fs", os.clock() - scanStart))
    end
    pcall(function()
        for _, d in ipairs(ReplicatedStorage:GetDescendants()) do add(d) end
    end)
    RuntimeLog.Log("HOOK", "candidate scan ReplicatedStorage found=" .. #list
        .. " cost=" .. string.format("%.4fs", os.clock() - scanStart))
    pcall(function()
        local ps = LocalPlayer:FindFirstChild("PlayerScripts")
        if ps then
            for _, d in ipairs(ps:GetDescendants()) do add(d) end
        end
    end)
    for i, c in ipairs(list) do
        RuntimeLog.Log("HOOK", string.format("candidate %d/%d name=%s full=%s",
            i, #list, tostring(c.Name), tostring(c:GetFullName())))
    end
    RuntimeLog.Log("HOOK", string.format("candidate scan DONE list=%d cost=%.4fs",
        #list, os.clock() - scanStart))
    return list
end

local function installBallHookCandidate(candidate)
    local fullName = tostring(candidate)
    pcall(function() fullName = candidate:GetFullName() end)
    local reqStart = os.clock()
    RuntimeLog.Log("HOOK", "require BEGIN " .. fullName)
    local ok, module = pcall(require, candidate)
    RuntimeLog.Log("HOOK", string.format("require END ok=%s moduleType=%s cost=%.4fs err=%s",
        tostring(ok), type(module), os.clock() - reqStart,
        ok and "-" or tostring(module)))
    if not ok then return false end
    local findStart = os.clock()
    local target = findRenderTable(module)
    RuntimeLog.Log("HOOK", string.format("findRenderTable found=%s cost=%.4fs",
        tostring(target ~= nil), os.clock() - findStart))
    if target and type(target.Render) == "function"
        and target.Render ~= hookShared.Wrapper then
        local original = target.Render
        local function wrapper(state)
            local handler = hookShared.Handler
            if type(handler) == "function" then
                local okHandler, handlerErr = pcall(handler, state)
                if not okHandler then
                    RuntimeLog.Error("hook handler", handlerErr)
                end
            end
            return original(state)
        end
        RuntimeLog.Log("HOOK", "hook WRITE Render BEGIN on " .. fullName)
        local okWrite, writeErr = pcall(function()
            target.Render = wrapper
        end)
        RuntimeLog.Log("HOOK", "hook WRITE Render END ok=" .. tostring(okWrite)
            .. " err=" .. tostring(writeErr))
        if okWrite then
            hookShared.Target = target
            hookShared.Wrapper = wrapper
            RuntimeLog.Log("HOOK", "hook INSTALLED on " .. fullName)
            return true
        end
    end
    RuntimeLog.Log("HOOK", "candidate rejected (no usable Render): " .. fullName)
    return false
end

local function installBallHook()
    if hookInstalled() then return true end
    for _, candidate in ipairs(candidateBallModules()) do
        if installBallHookCandidate(candidate) then return true end
    end
    return false
end

-- Smooth ball hook loading: scan and require one candidate at a time in a
-- separate task. The whole load must finish inside 5 seconds, so the loop
-- stops at the 4.7 second deadline and keeps the fallback scan running.
local function startBallHookLoader()
    RuntimeLog.Log("HOOK", "startBallHookLoader called; alreadyInstalled="
        .. tostring(hookInstalled()))
    task.spawn(function()
        local started = os.clock()
        local deadline = started + 4.7
        local tried = {}
        local candidates = nil
        local candidateIndex = 1
        local nextScan = started + 0.6
        RuntimeLog.Log("HOOK", "loader task started; deadline=+4.7s")
        while running and not hookInstalled() do
            local now = os.clock()
            if now >= deadline then
                RuntimeLog.Log("HOOK", "loader deadline reached; installed=false")
                break
            end
            if not candidates then
                if now < nextScan then
                    RuntimeLog.Log("HOOK", string.format("loader wait %.3fs for next scan",
                        nextScan - now))
                    task.wait(math.min(nextScan - now, deadline - now))
                else
                    candidates = candidateBallModules()
                    candidateIndex = 1
                end
            end
            if candidates then
                while candidateIndex <= #candidates
                    and tried[candidates[candidateIndex]] do
                    candidateIndex = candidateIndex + 1
                end
                if candidateIndex <= #candidates then
                    local candidate = candidates[candidateIndex]
                    candidateIndex = candidateIndex + 1
                    tried[candidate] = true
                    RuntimeLog.Log("HOOK", "loader trying candidate "
                        .. tostring(candidate))
                    installBallHookCandidate(candidate)
                    if hookInstalled() then
                        RuntimeLog.Log("HOOK", "loader success; installed=true")
                        break
                    end
                    local remaining = deadline - os.clock()
                    if remaining > 0 then
                        task.wait(math.min(0.2, remaining))
                    end
                else
                    candidates = nil
                    nextScan = os.clock() + 0.5
                    RuntimeLog.Log("HOOK", "loader exhausted candidate list; rescan in 0.5s")
                    local remaining = deadline - os.clock()
                    if remaining > 0 then
                        task.wait(math.min(0.2, remaining))
                    end
                end
            end
        end
        RuntimeLog.Log("HOOK", string.format("loader task exited; installed=%s cost=%.3fs",
            tostring(hookInstalled()), os.clock() - started))
    end)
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
    if not e.HookFirstSeen then e.HookFirstSeen = now end
    e.Phasing = state.isPhasingThrough == true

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
        hookShared.BallBody = body
        hookShared.BallPos = pos
        hookShared.BallSeenAt = now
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
local REFIRE_FLOOR = 0.2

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
    local scanStart = os.clock()
    local children, parts = 0, 0
    for _, child in ipairs(workspace:GetChildren()) do
        children = children + 1
        if child:IsA("BasePart") and child.Name == BALL_NAME then
            getEntry(child)
            parts = parts + 1
        end
    end
    RuntimeLog.Log("TRACK", string.format("fallback scan children=%d ballParts=%d cost=%.4fs",
        children, parts, os.clock() - scanStart))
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

--==== Decision: find the incoming targeted ball ====--
RuntimeLog.Log("SECTION", "AutoParry decision/firing definitions begin")
local lastDecide = -1e9
local gBest = nil
local gAnyClose = false
local gCloseVel = 0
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
        gAnyClose = false
        gCloseVel = 0
        return
    end

    if (humanoid and humanoid.Health <= 0) or character:FindFirstChild("FakeRoot") then
        gBest = nil
        gAnyClose = false
        gCloseVel = 0
        return
    end

    local ppos = root.Position
    if not isFiniteVector(ppos) then
        gBest = nil
        gAnyClose = false
        gCloseVel = 0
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
    local baseR = Config.ParryDistance
    local maxCap = math.max(baseR, MAX_HIT_RADIUS)
    local contactR = baseR * CONTACT_MULT
    local faceR = baseR * FACE_FACTOR
    local closeR = baseR * CLOSE_RATIO
    local clashR = CLASH_RADIUS
    local highlighted = isTargeted()

    local best, bestTime = nil, math.huge
    local anyClose, closeVel = false, 0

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
            local rvx = entry.Vel.X - pvx
            local rvy = entry.Vel.Y - pvy
            local rvz = entry.Vel.Z - pvz
            local vMag = math.sqrt(rvx * rvx + rvy * rvy + rvz * rvz)

            if entryTargetsMe(entry, highlighted) and entry.Vel.Magnitude > 0.1 then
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
                    anyClose = true
                    if vMag > closeVel then closeVel = vMag end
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
                        local radius = math.clamp(baseR + vMag * LATENCY_LEAD, baseR, cap)
                        if moving then radius = radius * MOVING_RADIUS_BOOST end
                        if entry.Acc.Magnitude > CURVE_THRESHOLD then
                            local cf = math.min(entry.Acc.Magnitude / CURVE_THRESHOLD, 4)
                            radius = math.min(radius * (CURVE_RADIUS_BOOST ^ (cf * 0.5)), cap)
                        end
                        local ht = predictHitTime(dx, dy, dz, rvx, rvy, rvz,
                            entry.Acc.X, entry.Acc.Y, entry.Acc.Z,
                            radius, paX, paY, paZ)
                        entry.HitTime = ht or math.huge
                        entry.Radius = radius
                        entry.Approaching = radial > 0.01
                        entry.Confirmed = ht ~= nil and checkTrajectoryIntersection(
                            bx, by, bz, entry.Vel.X, entry.Vel.Y, entry.Vel.Z,
                            ppos.X, ppos.Y, ppos.Z)
                        entry.CloseFlag = (dist0 <= closeR and radial > 0.01) or dist0 <= clashR
                        if CLASH_SPAM_ENABLED then
                            entry.CloseFlag = entry.CloseFlag or dist0 <= clashR + 3
                        end
                        if entry.CloseFlag and vMag > closeVel then
                            anyClose = true
                            closeVel = vMag
                        end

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
            end
        else
            resetThreat(entry)
        end
    end

    -- Clash bookkeeping (ported from basicAP.lua): a ball that is best and
    -- approaching while already inside the hardcoded clash radius gets a
    -- ClashUntil hold window.
    if CLASH_SPAM_ENABLED and best and best.Approaching then
        if best.Dist ~= nil and best.Dist <= clashR then
            best.ClashUntil = now + CLASH_HOLD
        end
    end

    gPlayerX, gPlayerY, gPlayerZ = ppos.X, ppos.Y, ppos.Z
    gBest, gAnyClose, gCloseVel = best, anyClose, closeVel
    lastDecide = now
end

--==== Firing: parry only at real contact / imminent contact ====
local function tryFire(now, best, atFace)
    -- Hard local floor: never emit more than one parry per 0.2s no matter
    -- how noisy the ball state or how often the target sits in the sphere.
    if now - lastParryAt < REFIRE_FLOOR then return false end
    -- If the game exposes the parry button's cooldown and it is still
    -- active, wait unless the ball is literally in our face (where a late
    -- parry would otherwise be missed completely).
    if gameOnCooldown() and not atFace then return false end
    RuntimeLog.Log("PARRY", string.format("FIRE atFace=%s body=%s dist=%s hitTime=%s",
        tostring(atFace), tostring(best.Body), tostring(best.Dist), tostring(best.HitTime)))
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

    -- autoparry.lua: a targeted ball already inside the close-range
    -- threshold with Radial > 0 fires immediately (when input is ready).
    if best.Radial and best.Radial > 0 and best.Dist ~= nil
        and best.Dist <= Config.CloseRangeThreshold then
        if inputReady() or atContact then
            if tryFire(now, best, atContact) then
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
        if best.HitTime <= age + CATCH_MARGIN + SIM_DT or dist <= effR then
            if best.Confirmed then threat = true end
        end
    end
    local clashWin = dist <= clashR + 3
    local urgent = CLASH_SPAM_ENABLED and best.ClashUntil and now < best.ClashUntil and clashWin
    if CLASH_SPAM_ENABLED and (urgent or (best.Approaching and dist <= clashR + 5)) then
        threat = true
    end
    if not threat then return end

    if not inputReady() and not atContact then
        return
    end

    if tryFire(now, best, atFace) then
        best.LastFire = now
    end
end

local function fireStep(now)
    local best = gBest
    if not best or not Config.AutoParry then return end
    if not best.Body or not best.Body.Parent then return end

    local baseR = Config.ParryDistance
    local contactR = baseR * CONTACT_MULT
    local faceR = baseR * FACE_FACTOR
    local closeR = baseR * CLOSE_RATIO
    local clashR = CLASH_RADIUS

    fireReference(now, best, baseR, contactR, faceR, closeR, clashR)
end

local spamLast = -1e9
local blatantRestore
resetParryState = function()
    lastParryAt = -math.huge
    lastDecide = -1e9
    spamLast = -1e9
    gBest = nil
    gAnyClose = false
    gCloseVel = 0
    resetPlayerMotion()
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

--==== AutoSpam driver (readable port of basicAP.lua's spamDriver) ====--
-- Hardcoded ON in this copy; no UI toggle. This is a separate spam path from
-- tryFire's 0.2s anti-double-fire floor, matching basicAP's click spam rate.
local function spamDriver()
    if not AUTO_SPAM_ENABLED or not running or not Config.AutoParry then return end
    if not gAnyClose and not gBest then return end

    local now = os.clock()
    if now - spamLast < math.max(AUTO_SPAM_RATE, AUTO_SPAM_MIN_CLICK_INTERVAL) then
        return
    end

    local atContact = gBest and gBest.Contact
    if Config.CooldownAware and not inputReady() and not atContact then
        return
    end

    local withinSpamRange = gAnyClose
        or (gBest and gBest.TargetsMe
            and (gBest.Contact or (gBest.Dist or math.huge) <= AUTO_SPAM_RANGE))
    if not withinSpamRange then return end

    if AUTO_SPAM_USE_CURVE_GUARD and gBest then
        local character = LocalPlayer.Character
        local root = character and character:FindFirstChild("HumanoidRootPart")
        if root then
            local rp = root.Position
            local faceRange = Config.ParryDistance * FACE_FACTOR
            if (gBest.Dist or math.huge) > faceRange
                and not checkTrajectoryIntersection(
                    gBest.bpx, gBest.bpy, gBest.bpz,
                    gBest.Vel.X, gBest.Vel.Y, gBest.Vel.Z,
                    rp.X, rp.Y, rp.Z) then
                return
            end
        end
    end

    spamLast = now
    parryClick(false)
    if gBest then gBest.LastFire = now end
end
connect(RunService.RenderStepped, spamDriver)

--==== Blatant (ride a moving ball that targets you) ====--
local blatant = {
    character = nil,
    root = nil,
    saved = nil,
    body = nil,
}
local BLANT_STALE_AFTER = 0.25

function blatantRestore()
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
RuntimeLog.Log("SECTION", "Utility engines shared helpers begin")

--==== Shared helpers for the utility features ====
local function getHRP(chr)
    if not chr then return nil end
    local hum = chr:FindFirstChildWhichIsA("Humanoid")
    if hum and hum.RootPart then return hum.RootPart end
    local root = chr:FindFirstChild("HumanoidRootPart")
    if root then return root end
    return chr.PrimaryPart
end

local function localRoot()
    local character = LocalPlayer.Character
    if not character then return nil end
    return getHRP(character)
end

local function isAlive()
    local character = LocalPlayer.Character
    if not character then return false end
    local hum = character:FindFirstChildWhichIsA("Humanoid")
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

--==== Auto Walk (from autoparry.lua) ====
-- Keeps the humanoid walking in the camera's forward direction while the
-- toggle is on. With Follow Ball enabled it walks toward the real Death Ball
-- reported by the ball module hook on the horizontal X/Z plane. Fallback
-- scanned parts never qualify as a Follow Ball target.
local autoWalkMoving = false
local followBallPart = nil
local followBallNextSelect = 0
local FOLLOW_BALL_HOOK_FRESH = 0.5

local function autoWalkHumanoid()
    if not isAlive() then return nil end
    local character = LocalPlayer.Character
    local hum = character and character:FindFirstChildWhichIsA("Humanoid")
    if hum and hum.Health > 0 then return hum end
    return nil
end

local function followBallValid(part)
    if not part or part.Parent == nil or not part:IsA("BasePart") then return false end
    if part.Name ~= "Part" and entries[part] == nil and hookShared.BallBody ~= part then
        return false
    end
    local character = LocalPlayer.Character
    if character and part:IsDescendantOf(character) then return false end
    local model = part:FindFirstAncestorOfClass("Model")
    if model and model:FindFirstChildOfClass("Humanoid") then return false end
    return true
end

-- Pick the real Death Ball only from hook-reported ball state. Parts found by
-- the fallback scan are still used for Auto Parry, but are never eligible as a
-- Follow Ball target, so fake/decoy or static map parts cannot pull the player.
local function hookFollowCandidate(body, entry, now)
    return body ~= nil and body.Parent ~= nil and followBallValid(body)
        and entry ~= nil and entry.Pos ~= nil
        and entry.HookTime > -1e8
        and (now - entry.HookTime) <= FOLLOW_BALL_HOOK_FRESH
end

local function findFollowBall(now)
    -- Keep the current hook-reported ball while it is still fresh. A ball that
    -- the hook says is targeting the player takes priority; otherwise stay on
    -- the locked ball until it disappears or the hook stops reporting it.
    if followBallPart and hookFollowCandidate(followBallPart, entries[followBallPart], now)
        and entries[followBallPart].TargetsMe then
        return followBallPart, entries[followBallPart].Pos
    end

    local bestBody, bestPos, bestScore, bestFirstSeen = nil, nil, -1, nil
    for body, entry in pairs(entries) do
        if hookFollowCandidate(body, entry, now) then
            local score = 0
            if entry.TargetsMe then score = score + 100 end
            if body == followBallPart then score = score + 40 end
            if body:FindFirstChildOfClass("Highlight") then score = score + 20 end
            if entry.Confirmed then score = score + 5 end
            local firstSeen = entry.HookFirstSeen or now
            if score > bestScore
                or (score == bestScore and bestFirstSeen and firstSeen < bestFirstSeen) then
                bestBody, bestPos, bestScore, bestFirstSeen =
                    body, entry.Pos, score, firstSeen
            end
        end
    end
    followBallPart = bestBody
    if bestBody then return bestBody, bestPos end
    return nil
end

-- Use the hook's exact position every frame while the selected ball is fresh.
-- Re-run selection only 10 times per second so the target cannot flip-flop
-- between frames. If the hook stops reporting, stop walking instead of
-- guessing from scanned workspace parts.
local function currentFollowBall(now)
    if followBallPart then
        local entry = entries[followBallPart]
        if hookFollowCandidate(followBallPart, entry, now) then
            if now < followBallNextSelect then
                return followBallPart, entry.Pos
            end
            followBallNextSelect = now + 0.1
            return findFollowBall(now)
        end
    end
    if now < followBallNextSelect then return nil end
    followBallNextSelect = now + 0.1
    return findFollowBall(now)
end

local function autoWalkRelease()
    autoWalkMoving = false
    local hum = autoWalkHumanoid()
    if hum then pcall(function() hum:Move(Vector3.zero, false) end) end
end

-- Camera-relative direction, matching the normal Auto Walk forward input so
-- the game accepts the movement on both desktop and mobile.
local function autoWalkMoveToward(hum, dir)
    local cam = workspace.CurrentCamera
    local cf = cam and cam.CFrame
    if cf then
        local look = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
        if look.Magnitude > 0.01 then
            look = look.Unit
            local right = Vector3.new(-look.Z, 0, look.X)
            local localDir = Vector3.new(dir:Dot(right), 0, -dir:Dot(look))
            if localDir.Magnitude > 0.01 then
                hum:Move(localDir.Unit, true)
                return
            end
        end
    end
    hum:Move(dir, false)
end

local function autoWalkStep()
    if not running then return end
    -- Follow Ball only works while the Auto Walk toggle is enabled.
    if not Config.AutoWalk then
        if autoWalkMoving then autoWalkRelease() end
        return
    end
    -- Auto Ready has priority while the intermission frame is visible.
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
        local ball, ballPos = currentFollowBall(os.clock())
        if ball and ballPos and root and root.Parent then
            local delta = ballPos - root.Position
            local flat = Vector3.new(delta.X, 0, delta.Z)
            local dist = flat.Magnitude
            if dist > 1.25 then
                autoWalkMoveToward(hum, flat / dist)
                autoWalkMoving = true
                return
            end
        end
        if autoWalkMoving then autoWalkRelease() end
        return
    end
    hum:Move(Vector3.new(0, 0, -1), true)
    autoWalkMoving = true
end

connect(RunService.RenderStepped, autoWalkStep)
autoWalkReset = function()
    autoWalkRelease()
    followBallPart = nil
    followBallNextSelect = 0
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

freezeReset = function() Config.Freeze = false end

do
    --==== Phase (formerly Noclip) ====
    -- Stable pass-through: only the character's parts lose collisions, applied
    -- before physics each step, so walls, entities and other obstacles cannot
    -- block movement. No CFrame height lock and no world-part edits, so Phase
    -- never floats, launches or drags the character around.
    local phaseSaved = {}

    local function phaseRestore()
        for part, prev in pairs(phaseSaved) do
            if part and part.Parent then
                pcall(function() part.CanCollide = prev end)
            end
        end
        table.clear(phaseSaved)
    end

    noclipReset = function()
        Config.Noclip = false
        phaseRestore()
    end

    connect(RunService.Stepped, function()
        if not running then return end
        local active = Config.Noclip and Config.NoclipMode ~= "None"
        if not active then
            if next(phaseSaved) ~= nil then phaseRestore() end
            return
        end
        local character = LocalPlayer.Character
        if not character then
            if next(phaseSaved) ~= nil then phaseRestore() end
            return
        end
        for part in pairs(phaseSaved) do
            if not part or not part.Parent then phaseSaved[part] = nil end
        end
        for _, v in ipairs(character:GetDescendants()) do
            if v:IsA("BasePart") then
                if phaseSaved[v] == nil then phaseSaved[v] = v.CanCollide end
                if v.CanCollide then
                    pcall(function() v.CanCollide = false end)
                end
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
            humanoid.WalkSpeed = Config.WalkSpeed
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
        humanoid.WalkSpeed = Config.WalkSpeed
    end

    connect(RunService.Heartbeat, function()
        if not running or not Config.WalkSpeedOn then return end
        local humanoid = walkHumanoid()
        if not humanoid then return end
        walkFightResets(humanoid) -- rebinds automatically after a respawn
        humanoid.WalkSpeed = Config.WalkSpeed -- per-frame re-apply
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

yLockReset = function() Config.YLock = false end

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
    for _, h in ipairs(plr.Character:GetDescendants()) do
        if typeof(h) == "Instance" and h.IsA and h.IsA("GuiObject") then
            local t = h:FindFirstChild("ESP_Tag")
            if t then pcall(function() t:Destroy() end) end
        end
    end
end

connect(Players.PlayerAdded, function(plr)
    if Config.NameTags and isInGame(plr) then
        task.defer(function() ensureEspTag(plr) end)
    end
end)

nameTagsReset = function()
    Config.NameTags = false
    for _, plr in ipairs(Players:GetPlayers()) do
        destroyEspTag(plr)
    end
end

if Config.NameTags then
    for _, plr in ipairs(Players:GetPlayers()) do
        if isInGame(plr) then ensureEspTag(plr) end
    end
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

--==== Auto Curve (ported directly from stizzyAP.lua) ====--
RuntimeLog.Log("SECTION", "Auto Curve definitions begin")--
-- Picks the exact same curve direction stizzyAP.lua turns the camera to,
-- but here the direction is substituted into the game's own cam-look
-- replicator table (CamLookReplicator.CurrentCamLook). The real camera is
-- never modified, so the player's view stays completely still while the
-- server still receives the same aim vector.
-- Modes: random, nearest, farthest, randomplayer, up, nearestup.
local autoCurveAimDir = nil
local autoCurveAimUntil = 0
local autoCurveRandomModes = { "nearest", "farthest", "randomplayer", "up", "nearestup" }
local autoCurveReplicator = nil
local autoCurveReplicatorState = nil
local autoCurveReplicatorOriginalMt = nil
local autoCurveReplicatorChecked = false
local autoCurveReplicatorNextTry = 0

local function isPlayerInMatch(plr)
    if not plr or plr == LocalPlayer then return false end
    return plr:GetAttribute("IsInGame") == true
end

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
        mode = autoCurveRandomModes[math.random(#autoCurveRandomModes)]
    end
    if mode == "up" then
        return (flat * 0.45 + Vector3.yAxis * 0.9).Unit
    end
    local nearestUp = (mode == "nearestup")
    if nearestUp then mode = "nearest" end
    if mode ~= "nearest" and mode ~= "farthest" and mode ~= "randomplayer" then
        mode = "randomplayer"
    end
    local character = LocalPlayer.Character
    local hrp = character and getHRP(character)
    if not (hrp and hrp.Parent) then return nil end

    -- Player modes only consider players currently in the match, using the
    -- same IsInGame check as dbSmallTools.lua's in-match player list.
    local best, bestValue = nil, nil
    for _, plr in ipairs(Players:GetPlayers()) do
        if isPlayerInMatch(plr) then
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
    if nearestUp then
        local delta = best.Position - cf.Position
        local flatTarget = Vector3.new(delta.X, 0, delta.Z)
        if flatTarget.Magnitude > 0.01 then
            flatTarget = flatTarget.Unit
        else
            flatTarget = flat
        end
        return (flatTarget * 0.45 + Vector3.yAxis * 0.9).Unit
    end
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
RuntimeLog.Log("SECTION", "Auto Rejoin definitions begin")
local LATENCY_REJOIN_WAIT = 60
local LATENCY_CLEAR_GRACE = 2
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
        attemptedJobs = {},
        fetching = false,
        nextFetch = 0,
        pollAt = 0,
        delayEnd = nil,
        winCheckAt = 0,
        winHit = false,
        latencyDeadline = nil,
        latencySavedDelay = nil,
        latencyLowAt = nil,
        latencyPing = nil,
        latencyCheckAt = 0,
        latencyPingItem = nil,
    }
    local ServerJson = game:GetService("HttpService")
    local GuiService = game:GetService("GuiService")
    local TeleportService = game:GetService("TeleportService")
    local Localization = game:GetService("LocalizationService")
    local StatsService = nil
    pcall(function() StatsService = game:GetService("Stats") end)

    local function readLatencyMs()
        if StatsService then
            if not rejoinState.latencyPingItem then
                local ok, item = pcall(function()
                    return StatsService.Network.ServerStatsItem["Data Ping"]
                end)
                if ok and item then rejoinState.latencyPingItem = item end
            end
            if rejoinState.latencyPingItem then
                local ok, value = pcall(function()
                    return rejoinState.latencyPingItem:GetValue()
                end)
                if ok and type(value) == "number" and value == value then
                    return value
                end
            end
        end
        local ok, seconds = pcall(function() return LocalPlayer:GetNetworkPing() end)
        if ok and type(seconds) == "number" and seconds == seconds and seconds >= 0 then
            return seconds * 1000
        end
        return nil
    end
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

    -- Recent-server history: remembered on-device so New mode does not bounce
    -- straight back to the server it just left (or pick the same "best"
    -- server again after a failed teleport).
    local REJOIN_HISTORY_PATH =
        "CBN_AutoRejoin_RecentServers_oldap_AutoRejoin_FollowBall_basicAP_Spam.txt"
    local REJOIN_HISTORY_TTL = 15 * 60
    local REJOIN_HISTORY_MAX = 40
    local recentServers = {}

    local function pruneRecentServers(now)
        now = now or os.time()
        for id, seenAt in pairs(recentServers) do
            if type(id) ~= "string" or type(seenAt) ~= "number"
                or now - seenAt > REJOIN_HISTORY_TTL then
                recentServers[id] = nil
            end
        end
    end

    local function loadRecentServers()
        if not (Persistence and Persistence.Available
            and type(Persistence.ReadFn) == "function") then
            return
        end
        local ok, text = pcall(Persistence.ReadFn, REJOIN_HISTORY_PATH)
        if not ok or type(text) ~= "string" then return end
        local now = os.time()
        for line in string.gmatch(text, "[^\r\n]+") do
            local id, stamp = string.match(line, "^([%w%-]+)|(%d+)$")
            local seenAt = tonumber(stamp)
            if id and id ~= "" and seenAt and now - seenAt <= REJOIN_HISTORY_TTL then
                recentServers[id] = seenAt
            end
        end
    end

    local function saveRecentServers()
        if not (Persistence and Persistence.Available
            and type(Persistence.WriteFn) == "function") then
            return
        end
        local now = os.time()
        pruneRecentServers(now)
        local entries = {}
        for id, seenAt in pairs(recentServers) do
            entries[#entries + 1] = { id = id, seenAt = seenAt }
        end
        table.sort(entries, function(a, b)
            if a.seenAt ~= b.seenAt then return a.seenAt > b.seenAt end
            return a.id < b.id
        end)
        local lines = {}
        for i = 1, math.min(#entries, REJOIN_HISTORY_MAX) do
            lines[#lines + 1] = entries[i].id .. "|" .. tostring(entries[i].seenAt)
        end
        pcall(Persistence.WriteFn, REJOIN_HISTORY_PATH, table.concat(lines, "\n"))
    end

    local function rememberServers(...)
        local now = os.time()
        local changed = false
        for i = 1, select("#", ...) do
            local id = select(i, ...)
            if type(id) == "string" and id ~= "" then
                recentServers[id] = now
                changed = true
            end
        end
        if changed then saveRecentServers() end
    end

    loadRecentServers()

    -- Closest-region server picking (New mode):
    --  1. Public server list for player counts (> 6 players, not full).
    --  2. RoValra public API maps each JobId to its datacenter region.
    --  3. Pick your own country first, then EU countries (UK, France, Germany,
    --     Netherlands, ...), skipping recently used and already-failed servers.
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
        ["United States"] = "US", ["Brazil"] = "BR",
        ["Philippines"] = "PH", ["Singapore"] = "SG",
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
            "https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100&excludeFullGames=true",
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
                -- Death Ball caps servers at 10. If the API omits maxPlayers,
                -- assume that cap and never select a full server.
                local cap = maxPlayers > 0 and maxPlayers or 10
                if playing > 0 and playing < cap then
                    list[#list + 1] = {
                        id = srv.id,
                        playing = playing,
                        maxPlayers = cap,
                        ping = tonumber(srv.ping) or math.huge,
                    }
                end
            end
        end
        -- Fullest joinable servers first so they get region lookup first.
        table.sort(list, function(a, b)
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

    -- In-game ServerSelector server list, read without opening the GUI:
    --   Values.SERVER_SELECTOR_TYPE:Get() -> serverType ("StandardBeginner")
    --   Actions.GET_SERVER_LIST:Invoke(serverType) -> success, data, canReserve
    -- data is keyed by country plus "All". Each entry has JobId, ServerType,
    -- ServerMapKey, PlayerCount, MaxPlayers, Country and Meta.Region.
    -- Actions.JOIN_SERVER_FROM_LIST:Fire(serverType, serverMapKey, jobId) is
    -- the same action the row JOIN button uses.
    local ingameJoinTargets = {}
    local ingameActions = nil

    local function getIngameActions()
        if ingameActions then return ingameActions end
        local ok, actions = pcall(function()
            local replicatedStorage = game:GetService("ReplicatedStorage")
            local module = replicatedStorage:FindFirstChild("Actions")
            if not module then return nil end
            return require(module)
        end)
        if ok and type(actions) == "table" then
            ingameActions = actions
            return ingameActions
        end
        return nil
    end

    local function fetchIngameServers()
        local ok, list = pcall(function()
            local replicatedStorage = game:GetService("ReplicatedStorage")
            local valuesModule = replicatedStorage:FindFirstChild("Values")
            local actions = getIngameActions()
            if not valuesModule or not actions then return nil end
            local values = require(valuesModule)
            local selector = values and values.SERVER_SELECTOR_TYPE
            local serverType = nil
            if selector ~= nil then
                if type(selector.Get) == "function" then
                    serverType = selector:Get()
                elseif type(selector) == "string" then
                    serverType = selector
                end
            end
            if type(serverType) ~= "string" or serverType == "" then return nil end
            local remote = actions.GET_SERVER_LIST
            if not remote then return nil end
            local successFlag, data = remote:Invoke(serverType)
            if not successFlag or type(data) ~= "table" then return nil end
            local entries = data.All
            if type(entries) ~= "table" then
                entries = {}
                for key, group in pairs(data) do
                    if key ~= "All" and type(group) == "table" then
                        for _, item in ipairs(group) do
                            entries[#entries + 1] = item
                        end
                    end
                end
            end
            local servers, regions, joinTargets, seen = {}, {}, {}, {}
            for _, item in ipairs(entries) do
                if type(item) == "table" and type(item.JobId) == "string"
                    and item.JobId ~= "" and item.JobId ~= game.JobId
                    and not seen[item.JobId] then
                    local playing = tonumber(item.PlayerCount) or 0
                    local maxPlayers = tonumber(item.MaxPlayers) or 0
                    -- Death Ball caps servers at 10. If the API omits
                    -- maxPlayers, assume that cap and never pick a full server.
                    local cap = maxPlayers > 0 and maxPlayers or 10
                    if playing > 0 and playing < cap then
                        seen[item.JobId] = true
                        local country = item.Country
                        local code = nil
                        if type(country) == "string" then
                            code = COUNTRY_NAMES[country]
                            if not code and #country == 2 then
                                code = string.upper(country)
                            end
                        end
                        local region = nil
                        if type(item.Meta) == "table"
                            and type(item.Meta.Region) == "string" then
                            region = item.Meta.Region
                        end
                        servers[#servers + 1] = {
                            id = item.JobId,
                            playing = playing,
                            maxPlayers = cap,
                            ping = math.huge,
                            country = code,
                            region = region,
                        }
                        if code then regions[item.JobId] = code end
                        joinTargets[item.JobId] = {
                            serverType = item.ServerType or serverType,
                            serverMapKey = item.ServerMapKey,
                        }
                    end
                end
            end
            table.sort(servers, function(a, b)
                if a.playing ~= b.playing then return a.playing > b.playing end
                return a.id < b.id
            end)
            return { servers = servers, regions = regions, joinTargets = joinTargets }
        end)
        if not ok or type(list) ~= "table" or #list.servers == 0 then
            RuntimeLog.Log("REJOIN", "in-game server list unavailable; using public list")
            return nil
        end
        for id, target in pairs(list.joinTargets) do
            ingameJoinTargets[id] = target
        end
        RuntimeLog.Log("REJOIN", string.format(
            "in-game server list servers=%d", #list.servers))
        return list
    end

    local function pickNewServer()
        if picking then return nil end
        picking = true
        local servers, regions
        local source = Config.AutoRejoinServerList or "ingame"
        local ingame = nil
        if source == "public" then
            RuntimeLog.Log("REJOIN", "server list source=public (setting)")
        else
            ingame = fetchIngameServers()
        end
        if ingame then
            servers = ingame.servers
            regions = ingame.regions
        else
            servers = fetchPublicServers()
            if not servers or #servers == 0 then
                picking = false
                return nil
            end
            regions = annotateRegions(servers)
        end
        picking = false
        local priority = priorityCountries()
        local now = os.time()

        local function recentTime(id)
            local seenAt = recentServers[id]
            if type(seenAt) == "number" and now - seenAt <= REJOIN_HISTORY_TTL then
                return seenAt
            end
            return nil
        end

        local function usable(id, skipRecent, skipAttempted)
            if type(id) ~= "string" or id == "" or id == game.JobId then return false end
            if skipAttempted and rejoinState.attemptedJobs[id] then return false end
            if skipRecent and recentTime(id) ~= nil then return false end
            return true
        end

        local function fullerOrLowerPing(srv, best)
            if not best then return true end
            if srv.playing ~= best.playing then return srv.playing > best.playing end
            return srv.ping < best.ping
        end

        local function pickByRegion(skipRecent, skipAttempted)
            -- Region priority comes first: own country, then EU countries.
            -- Within that region, pick the fullest joinable server (9/10
            -- first, then 8, 7, ...), using lower ping only as a tie-breaker.
            for _, country in ipairs(priority) do
                local best = nil
                for _, srv in ipairs(servers) do
                    if regions[srv.id] == country
                        and usable(srv.id, skipRecent, skipAttempted)
                        and fullerOrLowerPing(srv, best) then
                        best = srv
                    end
                end
                if best then return best.id end
            end
            return nil
        end

        local function pickRecentByRegion(skipAttempted)
            -- Queue fallback: reuse a previously joined preferred-region
            -- server before considering another region. Fullest server wins;
            -- equal populations rotate through the oldest queued entry.
            for _, country in ipairs(priority) do
                local best, bestSeen = nil, nil
                for _, srv in ipairs(servers) do
                    local seenAt = recentTime(srv.id)
                    if regions[srv.id] == country and seenAt
                        and usable(srv.id, false, skipAttempted) then
                        if not best
                            or srv.playing > best.playing
                            or (srv.playing == best.playing
                                and (seenAt < bestSeen
                                    or (seenAt == bestSeen and srv.ping < best.ping))) then
                            best, bestSeen = srv, seenAt
                        end
                    end
                end
                if best then return best.id end
            end
            return nil
        end

        local function pickAnyServer(skipRecent, skipAttempted)
            -- Fallback when region lookup fails/omits servers: still pick a
            -- real public server, never the current one.
            local best = nil
            for _, srv in ipairs(servers) do
                if usable(srv.id, skipRecent, skipAttempted) then
                    if not best or srv.playing > best.playing
                        or (srv.playing == best.playing and srv.ping < best.ping) then
                        best = srv
                    end
                end
            end
            return best and best.id or nil
        end

        local function pickAnyRecent(skipAttempted)
            local best, bestSeen = nil, nil
            for _, srv in ipairs(servers) do
                local seenAt = recentTime(srv.id)
                if seenAt and usable(srv.id, false, skipAttempted) then
                    if not best
                        or srv.playing > best.playing
                        or (srv.playing == best.playing
                            and (seenAt < bestSeen
                                or (seenAt == bestSeen and srv.ping < best.ping))) then
                        best, bestSeen = srv, seenAt
                    end
                end
            end
            return best and best.id or nil
        end

        -- Queue order (fullest joinable server first within each region):
        -- 1) fresh server in preferred region
        -- 2) previously joined server queued in preferred region
        -- 3) fresh server in another region
        -- 4) previously joined server queued in another region
        -- 5) retry a preferred-region server already attempted this loop
        -- 6) any remaining server
        return pickByRegion(true, true)
            or pickRecentByRegion(true)
            or pickAnyServer(true, true)
            or pickAnyRecent(true)
            or pickByRegion(true, false)
            or pickRecentByRegion(false)
            or pickAnyServer(false, false)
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
        local function usableTarget(id)
            return type(id) == "string" and id ~= "" and id ~= game.JobId
                and not rejoinState.attemptedJobs[id]
        end

        local jobId = rejoinState.cachedJob
        rejoinState.cachedJob = nil
        if not usableTarget(jobId) then
            local okPick, picked = pcall(pickNewServer)
            if okPick and usableTarget(picked) then
                jobId = picked
            else
                jobId = nil
            end
        end
        if not jobId then
            RuntimeLog.Log("REJOIN", "new server: no different public server available yet")
            return false
        end

        -- Remember both servers before the teleport call: the next script
        -- launch reads this file, and a failed teleport in this loop will not
        -- select the same target again.
        rejoinState.attemptedJobs[jobId] = true
        rememberServers(game.JobId, jobId)
        -- Use the game's own join action (same as the row JOIN button) when
        -- the target came from the in-game server list.
        local source = Config.AutoRejoinServerList or "ingame"
        local target = source ~= "public" and ingameJoinTargets[jobId] or nil
        local actions = getIngameActions()
        local ok = false
        if target and actions and actions.JOIN_SERVER_FROM_LIST then
            ok = pcall(function()
                actions.JOIN_SERVER_FROM_LIST:Fire(
                    target.serverType, target.serverMapKey, jobId)
            end)
        end
        if not ok then
            ok = pcall(function()
                TeleportService:TeleportToPlaceInstance(game.PlaceId, jobId, player)
            end)
        end
        if not ok then
            RuntimeLog.Log("REJOIN", "new server teleport failed target=" .. tostring(jobId))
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
        if rejoinState.latencyDeadline ~= nil then
            -- The latency countdown keeps priority. Remember any new normal
            -- delay so it can resume if latency drops before the countdown ends.
            if Config.AutoRejoinDelayOn then
                local total = totalDelay()
                rejoinState.latencySavedDelay = total > 0 and total or nil
            else
                rejoinState.latencySavedDelay = nil
            end
            return
        end
        if Config.AutoRejoinDelayOn then
            local total = totalDelay()
            if total > 0 then
                rejoinState.delayEnd = os.clock() + total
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
            rejoinState.latencyDeadline = nil
            rejoinState.latencySavedDelay = nil
            rejoinState.latencyLowAt = nil
            rejoinState.latencyPing = nil
            rejoinState.latencyCheckAt = 0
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
                math.floor(tonumber(Config.AutoRejoinMinWins) or 1500), 1, 999999)
            if now >= rejoinState.winCheckAt then
                rejoinState.winCheckAt = now + 0.5
                rejoinState.winHit = hasHighWinPlayer(winRequired)
            end
        else
            rejoinState.winCheckAt = 0
            rejoinState.winHit = false
        end

        -- Latency rule: when ping stays at or above the limit, run a 60s
        -- countdown. It pauses the Activate-after-duration timer while active,
        -- so it has priority over that timer.
        local latencyRequired = nil
        if Config.AutoRejoinLatencyOn == true then
            latencyRequired = math.clamp(
                math.floor(tonumber(Config.AutoRejoinMaxLatency) or 200),
                0, 999999999)
        end
        if latencyRequired ~= nil then
            if now >= rejoinState.latencyCheckAt then
                rejoinState.latencyCheckAt = now + 0.25
                local raw = readLatencyMs()
                if raw then
                    if rejoinState.latencyPing then
                        rejoinState.latencyPing = rejoinState.latencyPing * 0.6 + raw * 0.4
                    else
                        rejoinState.latencyPing = raw
                    end
                end
            end
            local latencyHit = rejoinState.latencyPing ~= nil
                and rejoinState.latencyPing >= latencyRequired
            if latencyHit then
                rejoinState.latencyLowAt = nil
                if rejoinState.latencyDeadline == nil then
                    rejoinState.latencySavedDelay = rejoinState.delayEnd
                        and math.max(0, rejoinState.delayEnd - now) or nil
                    rejoinState.delayEnd = nil
                    rejoinState.latencyDeadline = now + LATENCY_REJOIN_WAIT
                end
            elseif rejoinState.latencyDeadline ~= nil then
                if not rejoinState.latencyLowAt then
                    rejoinState.latencyLowAt = now
                end
                if now - rejoinState.latencyLowAt >= LATENCY_CLEAR_GRACE then
                    rejoinState.latencyDeadline = nil
                    rejoinState.latencyLowAt = nil
                    if Config.AutoRejoinDelayOn and rejoinState.latencySavedDelay ~= nil then
                        rejoinState.delayEnd = now + rejoinState.latencySavedDelay
                    end
                    rejoinState.latencySavedDelay = nil
                end
            else
                rejoinState.latencyLowAt = nil
            end
        elseif rejoinState.latencyDeadline ~= nil then
            rejoinState.latencyDeadline = nil
            rejoinState.latencyLowAt = nil
            if Config.AutoRejoinDelayOn and rejoinState.latencySavedDelay ~= nil then
                rejoinState.delayEnd = now + rejoinState.latencySavedDelay
            end
            rejoinState.latencySavedDelay = nil
        end
        if latencyRequired == nil then
            rejoinState.latencyPing = nil
            rejoinState.latencyCheckAt = 0
        end

        local minPlayersHit = minRequired ~= nil
            and otherPlayerCount() < minRequired
        local minWinsHit = winRequired ~= nil
            and rejoinState.winHit == true
        -- Minimum player amount and minimum wins have priority over every
        -- timer. The latency countdown has priority over the
        -- Activate-after-duration timer.
        if minPlayersHit or minWinsHit then
            rejoinState.delayEnd = nil
            rejoinState.latencyDeadline = nil
            rejoinState.latencySavedDelay = nil
            rejoinState.latencyLowAt = nil
            startRejoinLoop(true)
        elseif rejoinState.latencyDeadline ~= nil then
            if now >= rejoinState.latencyDeadline then
                rejoinState.latencyDeadline = nil
                rejoinState.latencySavedDelay = nil
                rejoinState.latencyLowAt = nil
                rejoinState.delayEnd = nil
                startRejoinLoop(true)
            end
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
RuntimeLog.Log("ENGINE", "initAutoRejoin END")
-- If AutoRejoin starts enabled, start a fresh timer or rejoin right away
-- without waiting for a manual toggle click.
if Config.AutoRejoin and autoRejoinForce then
    RuntimeLog.Log("ENGINE", "autoRejoinForce BEGIN (AutoRejoin=true)")
    autoRejoinForce()
    RuntimeLog.Log("ENGINE", "autoRejoinForce END")
end

--==== Main loop ====--
RuntimeLog.Log("SECTION", "Main loop section begin")
local nextPrune = 0
RuntimeLog.NextMainSummary = os.clock()
RuntimeLog.SummaryFrames = 0
RuntimeLog.SummaryLoopTotal = 0
RuntimeLog.SummaryLoopMax = 0
RuntimeLog.SummaryGapMax = 0
RuntimeLog.LastMainBeat = os.clock()
startBallHookLoader()

-- Lightweight watchdog active only during the 10-second log window. It records
-- the last main-loop phase if a frame or the whole loop stalls.
task.spawn(function()
    while running and RuntimeLog.Enabled do
        task.wait(0.1)
        local now = os.clock()
        if now - RuntimeLog.Start >= RuntimeLog.Limit then break end
        RuntimeLog.Log("WATCH", string.format(
            "stage=%s phase=%s frame=%d beatAge=%.3fs entries=%s hook=%s",
            tostring(RuntimeLog.Stage), tostring(RuntimeLog.MainPhase),
            RuntimeLog.FrameCount or 0, now - (RuntimeLog.LastMainBeat or now),
            tostring(RuntimeLog.EntryCount or "?"),
            tostring(RuntimeLog.HookInstalled or "?")))
    end
end)

connect(RunService.Heartbeat, function()
    if not running then return end
    local now = os.clock()
    local frameStart = now
    local frameGap = now - (RuntimeLog.LastMainBeat or now)
    RuntimeLog.LastMainBeat = now
    RuntimeLog.FrameCount = (RuntimeLog.FrameCount or 0) + 1

    RuntimeLog.MainPhase = "camera"
    refreshCameraMute()
    RuntimeLog.MainPhase = "gui"
    refreshGuiButtons(now)

    RuntimeLog.MainPhase = "track"
    scanFallbackBalls(now)
    sampleFallbackBalls(now)

    if Config.AutoParry then
        RuntimeLog.MainPhase = "decide"
        decideStep(now)
        RuntimeLog.MainPhase = "fire"
        fireStep(now)
    else
        gBest = nil
    end

    RuntimeLog.MainPhase = "blatant"
    blatantStep()
    RuntimeLog.MainPhase = "curve"
    autoCurveStep(now)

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

    local loopCost = os.clock() - frameStart
    if RuntimeLog.Enabled then
        RuntimeLog.SummaryFrames = (RuntimeLog.SummaryFrames or 0) + 1
        RuntimeLog.SummaryLoopTotal = (RuntimeLog.SummaryLoopTotal or 0) + loopCost
        if loopCost > (RuntimeLog.SummaryLoopMax or 0) then
            RuntimeLog.SummaryLoopMax = loopCost
        end
        if frameGap > (RuntimeLog.SummaryGapMax or 0) then
            RuntimeLog.SummaryGapMax = frameGap
        end
        if frameGap > 0.12 then
            RuntimeLog.Log("FRAME_GAP", string.format(
                "gap=%.3fs frame=%d stage=%s phase=%s",
                frameGap, RuntimeLog.FrameCount, tostring(RuntimeLog.Stage),
                tostring(RuntimeLog.MainPhase)))
        end
        if loopCost > 0.05 then
            RuntimeLog.Log("SLOW_FRAME", string.format(
                "cost=%.3fs frame=%d phase=%s entries=%s",
                loopCost, RuntimeLog.FrameCount, tostring(RuntimeLog.MainPhase),
                tostring(RuntimeLog.EntryCount or "?")))
        end
        if now >= (RuntimeLog.NextMainSummary or 0) then
            RuntimeLog.NextMainSummary = now + 0.1
            local entryCount, hookEntries, confirmed = 0, 0, 0
            for _, entry in pairs(entries) do
                entryCount = entryCount + 1
                if entry.HookTime > -1e8 and now - entry.HookTime < 0.75 then
                    hookEntries = hookEntries + 1
                end
                if entry.Confirmed then confirmed = confirmed + 1 end
            end
            RuntimeLog.EntryCount = entryCount
            RuntimeLog.HookInstalled = hookInstalled()
            local frames = RuntimeLog.SummaryFrames or 0
            local avgCost = frames > 0 and (RuntimeLog.SummaryLoopTotal / frames) or 0
            RuntimeLog.Log("LOOP", string.format(
                "frames=%d avg=%.4fs max=%.4fs maxGap=%.4fs entries=%d hookEntries=%d confirmed=%d hook=%s autoParry=%s gBest=%s phase=%s stage=%s",
                frames, avgCost, RuntimeLog.SummaryLoopMax or 0,
                RuntimeLog.SummaryGapMax or 0, entryCount, hookEntries, confirmed,
                tostring(RuntimeLog.HookInstalled), tostring(Config.AutoParry),
                tostring(gBest ~= nil), tostring(RuntimeLog.MainPhase),
                tostring(RuntimeLog.Stage)))
            RuntimeLog.SummaryFrames = 0
            RuntimeLog.SummaryLoopTotal = 0
            RuntimeLog.SummaryLoopMax = 0
            RuntimeLog.SummaryGapMax = 0
        end
    end
end)

Loader.Step(96, "Warming up Main loop...")
Loader.Finish(gui)
RuntimeLog.Snapshot("startup complete")

_G.__AutoParryScratchV2 = {
    Connections = connections,
    Config = Config,
    Stop = function()
        -- Flush any pending user change first, then pause saving so internal
        -- cleanup resets (Noclip=false, WalkSpeedOn=false, etc.) are not
        -- written over the user's saved preferences.
        pcall(function()
            if Persistence.Flush then Persistence.Flush() end
            Persistence.Paused = true
        end)
        running = false
        pcall(function() if Loader and Loader.Destroy then Loader.Destroy() end end)
        pcall(function() if noclipReset then noclipReset() end end)
        pcall(function() if walkSpeedReset then walkSpeedReset() end end)
        pcall(blatantRestore)
        pcall(restoreCameraInput)
        pcall(function() if autoCurveCleanup then autoCurveCleanup() end end)
        for _, connection in ipairs(connections) do
            pcall(function() connection:Disconnect() end)
        end
        table.clear(connections)
        if gui then pcall(function() gui:Destroy() end) end
    end,
}
