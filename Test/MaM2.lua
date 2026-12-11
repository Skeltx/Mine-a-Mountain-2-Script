--[[
    Mine a Mountain 2 — script by Skeltx
    v0.8 (dev)
    Features: crystal ESP (value/weight/income), teleports, autofarm, mountain demolition, movement, settings.
]]

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local vim = game:GetService("VirtualInputManager")

local lp = Players.LocalPlayer
local remotes = RS:WaitForChild("Remotes")
local crystalsFolder = workspace:WaitForChild("Crystals")

-- Any re-execution of the script invalidates loops from the previous instance.
local token = {}
getgenv().MaM2Token = token
local function alive()
    return getgenv().MaM2Token == token
end

local WINDUI_URL = "https://raw.githubusercontent.com/Skeltx/Mine-a-Mountain-2-Script/main/lib/WindUI.lua"
local okWind, WindUI = pcall(function()
    return loadstring(game:HttpGet(WINDUI_URL))()
end)
if not okWind or type(WindUI) ~= "table" then
    error("[MaM2] WindUI load failed: " .. tostring(WindUI))
end

-- ============================================================
-- Config
-- ============================================================
local CONFIG_PATH = "MaM2/config.json"
local cfg = {
    -- ESP
    espEnabled = false,
    espRarities = {},
    espRaritiesSet = false,
    espNames = false,
    espValue = false,
    espWeight = false,
    espIncome = false,
    espDistance = false,
    espScale = 100,
    espMaxDist = 2000,
    espMinValue = 0,
    espOnlyAccessible = false,

    -- Highlight
    hlEnabled = false,
    hlRarities = {},
    hlMinValue = 0,
    hlWeightMin = 0,
    hlWeightMax = 1000,

    -- Autofarm
    workerEnabled = false,
    autoSell = false,
    minRarity = "Common",
    workerMaxDist = 3000,
    considerCold = false,
    coldMargin = 15,
    maxAltitude = 450,
    minAltitude = 0,
    instantMine = false,

    -- Demolition (systematic mountain wipe)
    demoEnabled = false,
    demoPattern = "Pillars",
    demoAxis = "Vertical",
    demoStart = "Ground",
    demoStartHeight = 120,
    demoPillarOrder = "Bottom",
    demoCold = false,

    -- Skipped crystals
    skipEsp = false,
    skipAutoExclude = false,

    -- Teleports
    clickTP = false,
    tpStop = "",
    tpSpeed = 35,

    -- Movement
    speedEnabled = false,
    speedValue = 60,
    jumpEnabled = false,
    jumpValue = 70,
    infJump = false,
    noclip = false,
    fly = false,
    flySpeed = 80,
    fallProtection = false,

    -- Other
    fpsEnabled = false,
    fpsCap = 240,

    -- Menu
    menuKey = "RightControl",
    theme = "Dark",

    -- Bumped when saved flags must not be restored; v4 = no auto-save.
    schema = 4,
}

local function writeConfig()
    pcall(function()
        if makefolder then pcall(makefolder, "MaM2") end
        if writefile then writefile(CONFIG_PATH, HttpService:JSONEncode(cfg)) end
    end)
end

-- Settings are deliberately not persisted automatically: in-memory changes
-- are lost on re-inject unless the user presses "Save settings" in Settings.
local function saveConfig() end

local function loadConfig()
    pcall(function()
        if isfile and readfile and isfile(CONFIG_PATH) then
            local data = HttpService:JSONDecode(readfile(CONFIG_PATH))
            -- Configs from older builds may hold enabled flags; start clean.
            if type(data) == "table" and data.schema == cfg.schema then
                for k, v in pairs(data) do
                    if cfg[k] ~= nil and type(v) == type(cfg[k]) then cfg[k] = v end
                end
            end
        end
    end)
end
loadConfig()

-- ============================================================
-- Utils
-- ============================================================
local function num(v) return tonumber(v) or 0 end

local function keyCodeOf(name)
    if type(name) ~= "string" then return nil end
    local ok, code = pcall(function() return Enum.KeyCode[name] end)
    if ok and code then return code end
    return nil
end

local function parseValue(text)
    if type(text) ~= "string" then return nil end
    local s = text:lower():gsub("%s", "")
    if s == "" then return 0 end
    local numberPart, suffix = s:match("^([%d%.]+)([kmbt]?)$")
    if not numberPart then return nil end
    local value = tonumber(numberPart)
    if not value then return nil end
    local mult = ({ k = 1e3, m = 1e6, b = 1e9, t = 1e12 })[suffix] or 1
    return value * mult
end

local function formatShort(value)
    value = tonumber(value) or 0
    if value >= 1e9 then return string.format("%.2fb", value / 1e9) end
    if value >= 1e6 then return string.format("%.2fm", value / 1e6) end
    if value >= 1e3 then return string.format("%.1fk", value / 1e3) end
    return string.format("%d", value)
end

local function hrp()
    local ch = lp.Character
    return ch and ch:FindFirstChild("HumanoidRootPart")
end

local function distanceTo(pos)
    local h = hrp()
    return h and (pos - h.Position).Magnitude or math.huge
end

-- Bugged crystals may spawn high above the map; never target them.
local function aboveCeiling(pos)
    return (cfg.maxAltitude or 0) > 0 and pos.Y > cfg.maxAltitude
end

-- Underground / under-map crystals (below the configured floor).
local function belowFloor(pos)
    return pos.Y < (cfg.minAltitude or 0)
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

-- The server rejects mid-air teleports (character snaps back), so every
-- teleport is projected onto the floor below the target point.
local function floorPos(pos)
    rayParams.FilterDescendantsInstances = { lp.Character, crystalsFolder }
    local function cast(fromY, dist)
        local origin = Vector3.new(pos.X, fromY, pos.Z)
        local ok, hit = pcall(function()
            return workspace:Raycast(origin, Vector3.new(0, -dist, 0), rayParams)
        end)
        return ok and hit or nil
    end
    -- Prefer the floor just under the target (tunnels / mines).
    local hit = cast(pos.Y + 6, 90)
    if hit then
        return Vector3.new(pos.X, hit.Position.Y, pos.Z)
    end

    -- Inside a cave the short ray may start inside terrain. Look for a nearby
    -- walkable top surface instead of teleporting to the mountain above.
    local overlapParams = OverlapParams.new()
    overlapParams.FilterType = Enum.RaycastFilterType.Exclude
    overlapParams.FilterDescendantsInstances = { lp.Character, crystalsFolder }
    local okParts, parts = pcall(function()
        return workspace:GetPartBoundsInBox(
            CFrame.new(pos - Vector3.new(0, 6, 0)),
            Vector3.new(8, 14, 8),
            overlapParams
        )
    end)
    local bestTop = -math.huge
    if okParts and type(parts) == "table" then
        for _, part in ipairs(parts) do
            if part.CanCollide then
                local top = part.Position.Y + part.Size.Y * 0.5
                if top <= pos.Y + 1 and top > bestTop then
                    bestTop = top
                end
            end
        end
    end
    if bestTop > -math.huge then
        return Vector3.new(pos.X, bestTop, pos.Z)
    end

    -- Last resort: the crystal position itself; gravity settles the character.
    return pos
end

local function teleportTo(pos, offset)
    local h = hrp()
    if not h then return false end
    pos = floorPos(pos)
    offset = offset or Vector3.new(0, 3, 0)
    local ok = pcall(function() h.CFrame = CFrame.new(pos + offset) end)
    task.wait(0.4)
    local h2 = hrp()
    return ok and h2 ~= nil and (h2.Position - pos).Magnitude < 16
end

-- Long jumps get reverted by the game, so far targets are covered on foot:
-- one small CFrame step per frame at a speed that looks like normal running.
local function smoothTeleport(target, speed)
    speed = tonumber(speed) or tonumber(cfg.tpSpeed) or 35
    speed = math.clamp(speed, 5, 400)
    local root = hrp()
    if not root then return false end
    local start = root.Position
    local total = (target - start).Magnitude
    if total < 3 then return true end
    local stepLen = math.max(0.4, speed / 60)
    local steps = math.ceil(total / stepLen)
    local delta = (target - start) / steps
    local pos = start
    for i = 1, steps do
        local r = hrp()
        if not r then return false end
        pos = pos + delta
        r.CFrame = CFrame.new(pos)
        pcall(function()
            r.AssemblyLinearVelocity = Vector3.zero
        end)
        task.wait()
    end
    task.wait(0.35)
    local done = hrp()
    if not done then return false end
    local arrived = (done.Position - target).Magnitude < 100
    if not arrived then
        pcall(function()
            WindUI:Notify({
                Title = "Teleport reverted",
                Content = "The game pulled you back. Lower TP speed in Movement.",
                Duration = 6,
            })
        end)
    end
    return arrived
end

-- Instant jump first (fast when the game allows it); if it got reverted,
-- repeat the whole trip step by step.
local function travelTo(target)
    target = floorPos(target)
    if teleportTo(target) then
        return true
    end
    local root = hrp()
    if not root then return false end
    return smoothTeleport(target)
end

local function findPath(path)
    local node = workspace
    for part in tostring(path):gmatch("[^/]+") do
        node = node and node:FindFirstChild(part)
        if not node then return nil end
    end
    return node
end

local function partPos(inst)
    if not inst then return nil end
    if inst:IsA("BasePart") then return inst.Position end
    local direct = inst:FindFirstChild("HumanoidRootPart")
    if direct and direct:IsA("BasePart") then return direct.Position end
    local part = inst:FindFirstChildWhichIsA("BasePart", true)
    return part and part.Position or nil
end

-- ============================================================
-- Crystal data
-- ============================================================
local RARITIES = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Celestial", "Divine", "Eternal", "Secret" }
local RARITY_RANK = {}
for i, r in ipairs(RARITIES) do RARITY_RANK[r] = i end

-- Fresh installs start with everything selected; once the user touches the
-- dropdown, his choice (even "nothing selected") is kept.
if not cfg.espRaritiesSet then
    cfg.espRarities = table.clone(RARITIES)
end

local function raritySelected(rarity)
    local list = cfg.espRarities
    if type(list) ~= "table" then return true end
    for _, r in ipairs(list) do
        if r == rarity then return true end
    end
    return false
end

local RARITY_COLOR = {
    Common = Color3.fromRGB(190, 190, 190),
    Uncommon = Color3.fromRGB(110, 220, 140),
    Rare = Color3.fromRGB(90, 170, 255),
    Epic = Color3.fromRGB(180, 110, 255),
    Legendary = Color3.fromRGB(255, 190, 60),
    Mythic = Color3.fromRGB(255, 90, 140),
    Celestial = Color3.fromRGB(120, 240, 255),
    Divine = Color3.fromRGB(255, 240, 150),
    Eternal = Color3.fromRGB(255, 140, 40),
    Secret = Color3.fromRGB(255, 60, 60),
}

local function info(c)
    if not c or not c:IsA("MeshPart") then return nil end
    local rarity = tostring(c:GetAttribute("Rarity") or "Common")
    local weight = num(c:GetAttribute("WeightKg"))
    local value = num(c:GetAttribute("Value"))
    return {
        inst = c,
        name = tostring(c:GetAttribute("DisplayName") or c.Name),
        template = tostring(c:GetAttribute("Template") or c.Name),
        rarity = rarity,
        rank = RARITY_RANK[rarity] or 1,
        weight = weight,
        value = value,
        hp = num(c:GetAttribute("HP")),
        maxHp = num(c:GetAttribute("MaxHP")),
        embedded = c:GetAttribute("Embedded") == true,
        broken = c:GetAttribute("Broken") == true,
        perKg = weight > 0 and (value / weight) or 0,
    }
end

local function accessible(c)
    local i = info(c)
    if not i then return nil end
    if i.broken or i.embedded or i.value <= 0 then return nil end
    return i
end

local function rarityAtLeast(rarity, min)
    return (RARITY_RANK[rarity] or 1) >= (RARITY_RANK[min] or 1)
end

-- Income: BankRate is passive coins/sec from crystals placed on the plot.
-- Estimate marginal income per crystal as BankRate * value / sum(base values).
local incomeCache = { factor = nil, sum = 0, rate = 0 }
local function refreshIncome()
    local sum = 0
    local folder = workspace:FindFirstChild("BaseCrystals")
    if folder then
        for _, c in ipairs(folder:GetChildren()) do
            sum = sum + num(c:GetAttribute("Value"))
        end
    end
    local rate = num(lp:GetAttribute("BankRate"))
    incomeCache.sum = sum
    incomeCache.rate = rate
    incomeCache.factor = (sum > 0 and rate > 0) and (rate / sum) or nil
    return incomeCache.factor
end

local function incomeOf(value)
    return incomeCache.factor and (value * incomeCache.factor) or nil
end

-- ============================================================
-- Server events
-- ============================================================
local stats = {
    collected = 0,
    coinsStart = num(lp:GetAttribute("Coins")),
    backpackFull = false,
    status = "idle",
}

local collectSignal = 0
for _, d in ipairs(remotes:GetDescendants()) do
    local name = d.Name
    if name == "CrystalCollected" and (d:IsA("RemoteEvent") or d.ClassName == "UnreliableRemoteEvent") then
        pcall(function()
            d.OnClientEvent:Connect(function()
                collectSignal = collectSignal + 1
                stats.collected = stats.collected + 1
            end)
        end)
    elseif name == "BackpackFull" and (d:IsA("RemoteEvent") or d.ClassName == "UnreliableRemoteEvent") then
        pcall(function()
            d.OnClientEvent:Connect(function()
                stats.backpackFull = true
            end)
        end)
    end
end

-- ============================================================
-- Window
-- ============================================================
local previous = getgenv().MaM2
if previous and previous.window then
    pcall(function() previous.window:Destroy() end)
end

local Window = WindUI:CreateWindow({
    Title = "Mine a Mountain 2",
    Author = "by Skeltx",
    Folder = "Skeltx",
    Icon = "pickaxe",
    Theme = cfg.theme or "Dark",
    Size = UDim2.fromOffset(680, 480),
    Transparent = true,
    Resizable = true,
    HideSearchBar = false,
    ToggleKey = keyCodeOf(cfg.menuKey) or Enum.KeyCode.RightControl,
})

local espTab = Window:Tab({ Title = "ESP", Icon = "eye" })
local teleportsTab = Window:Tab({ Title = "Teleports", Icon = "crosshair" })
local farmTab = Window:Tab({ Title = "Autofarm", Icon = "bot" })
local moveTab = Window:Tab({ Title = "Movement", Icon = "zap" })
local eventsTab = Window:Tab({ Title = "Events", Icon = "calendar" })
local settingsTab = Window:Tab({ Title = "Settings", Icon = "settings" })
local otherTab = Window:Tab({ Title = "Other", Icon = "box" })
local debugTab = Window:Tab({ Title = "Debug", Icon = "bug" })

-- ============================================================
-- ESP
-- ============================================================
local espFolder = Instance.new("Folder")
espFolder.Name = "MaM2_ESP"
espFolder.Parent = workspace

local espState = { billboards = {}, highlights = {}, skipped = {} }

-- Crystals the worker gave up on. Weak keys: vanished crystals drop out.
local skipped = setmetatable({}, { __mode = "k" })
local excluded = setmetatable({}, { __mode = "k" })

-- Crystals whose teleport was reverted. Retrying the same spot forever looks
-- like "the worker stopped", so each failure parks the crystal for a while.
local tpCooldown = setmetatable({}, { __mode = "k" })
local TP_COOLDOWN = 8
local function tpCooling(inst)
    local t = tpCooldown[inst]
    if not t then return false end
    if os.clock() - t > TP_COOLDOWN then
        tpCooldown[inst] = nil
        return false
    end
    return true
end

local function clearESP()
    for _, bb in pairs(espState.billboards) do pcall(function() bb:Destroy() end) end
    espState.billboards = {}
end

local function clearHighlights()
    for _, hl in pairs(espState.highlights) do pcall(function() hl:Destroy() end) end
    espState.highlights = {}
end

local function makeBillboard(i)
    local bb = Instance.new("BillboardGui")
    bb.Name = "MaM2_ESP"
    bb.AlwaysOnTop = true
    bb.Size = UDim2.fromOffset(260, 56)
    bb.StudsOffset = Vector3.new(0, 2, 0)
    bb.MaxDistance = cfg.espMaxDist
    bb.Adornee = i.inst

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamBold
    label.TextSize = math.max(8, math.floor(14 * (cfg.espScale / 100)))
    label.TextWrapped = true
    label.TextStrokeTransparency = 0.4
    label.Text = ""
    label.Parent = bb
    bb.Parent = espFolder
    return bb, label
end

local function highlightMatches(i)
    if not cfg.hlEnabled then return false end
    if i.value < (cfg.hlMinValue or 0) then return false end
    if i.weight < (cfg.hlWeightMin or 0) then return false end
    if (cfg.hlWeightMax or 0) > 0 and i.weight > cfg.hlWeightMax then return false end
    -- Highlight follows the ESP rarity selection: what is not shown is not lit.
    return raritySelected(i.rarity)
end

local function buildText(i)
    local first = cfg.espNames and i.name or i.rarity
    local meta = {}
    if cfg.espValue then meta[#meta + 1] = formatShort(i.value) .. "$" end
    if cfg.espWeight then meta[#meta + 1] = string.format("%.1fkg", i.weight) end
    if cfg.espIncome then
        local inc = incomeOf(i.value)
        if inc then meta[#meta + 1] = string.format("+%.2f/s", inc) end
    end
    if cfg.espDistance then meta[#meta + 1] = string.format("%dm", math.floor(i.dist or 0)) end
    if #meta == 0 then return first end
    return first .. "\n" .. table.concat(meta, "  ")
end

local espShown = 0
-- BillboardGui per crystal is cheap, but 400+ labels are unreadable anyway.
local ESP_LIMIT = 400
local espLoop = task.spawn(function()
    while alive() do
        task.wait(0.35)
        local factor = refreshIncome()
        if factor then end
        if not cfg.espEnabled then
            clearESP()
            espShown = 0
        else
            local seen = {}
            local list = {}
            for _, c in ipairs(crystalsFolder:GetChildren()) do
                -- Same crystal set as the highlight by default: embedded and
                -- unpriced crystals are shown too, otherwise ESP looks empty
                -- next to a fully lit mountain.
                local i = info(c)
                if i and not i.broken and i.value >= (cfg.espMinValue or 0) and raritySelected(i.rarity)
                    and (not cfg.espOnlyAccessible or accessible(c)) then
                    local d = distanceTo(c.Position)
                    if d <= cfg.espMaxDist then
                        i.dist = d
                        list[#list + 1] = i
                    end
                end
            end
            table.sort(list, function(a, b) return a.dist < b.dist end)
            for idx = 1, math.min(#list, ESP_LIMIT) do
                local i = list[idx]
                seen[i.inst] = true
                local bb = espState.billboards[i.inst]
                local label
                if bb then
                    label = bb:FindFirstChildWhichIsA("TextLabel")
                else
                    bb, label = makeBillboard(i)
                    espState.billboards[i.inst] = bb
                end
                bb.MaxDistance = cfg.espMaxDist
                if label then
                    label.TextSize = math.max(8, math.floor(14 * (cfg.espScale / 100)))
                    label.TextColor3 = RARITY_COLOR[i.rarity] or Color3.new(1, 1, 1)
                    label.Text = buildText(i)
                end
            end
            espShown = math.min(#list, ESP_LIMIT)
            for inst, bb in pairs(espState.billboards) do
                if not seen[inst] then
                    pcall(function() bb:Destroy() end)
                    espState.billboards[inst] = nil
                end
            end
        end

        -- highlight is independent from ESP
        local seenHl = {}
        if cfg.hlEnabled then
            for _, c in ipairs(crystalsFolder:GetChildren()) do
                local i = info(c)
                if i and not i.broken and highlightMatches(i) then
                    seenHl[c] = true
                    if not espState.highlights[c] then
                        local hl = Instance.new("Highlight")
                        hl.Name = "MaM2_HL"
                        hl.Adornee = c
                        hl.FillColor = RARITY_COLOR[i.rarity] or Color3.new(1, 1, 1)
                        hl.FillTransparency = 0.6
                        hl.OutlineColor = Color3.new(1, 1, 1)
                        hl.OutlineTransparency = 0.4
                        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                        hl.Parent = espFolder
                        espState.highlights[c] = hl
                    end
                end
            end
        end
        for inst, hl in pairs(espState.highlights) do
            if not seenHl[inst] then
                pcall(function() hl:Destroy() end)
                espState.highlights[inst] = nil
            end
        end

        -- skipped crystals: red outlines so they can be mined by hand
        local seenSkip = {}
        if cfg.skipEsp then
            for inst in pairs(skipped) do
                if inst.Parent then
                    seenSkip[inst] = true
                    if not espState.skipped[inst] then
                        local hl = Instance.new("Highlight")
                        hl.Name = "MaM2_Skip"
                        hl.Adornee = inst
                        hl.FillColor = Color3.fromRGB(255, 45, 45)
                        hl.FillTransparency = 0.35
                        hl.OutlineColor = Color3.fromRGB(255, 0, 0)
                        hl.OutlineTransparency = 0
                        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                        hl.Parent = espFolder
                        espState.skipped[inst] = hl
                    end
                end
            end
        end
        for inst, hl in pairs(espState.skipped) do
            if not seenSkip[inst] then
                pcall(function() hl:Destroy() end)
                espState.skipped[inst] = nil
            end
        end
    end
end)

-- ============================================================
-- Teleports
-- ============================================================
local function topCrystal(scoreFn, rank)
    local list = {}
    for _, c in ipairs(crystalsFolder:GetChildren()) do
        local i = accessible(c)
        if i and not i.broken and not aboveCeiling(c.Position) and not belowFloor(c.Position) then
            i.score = scoreFn(i)
            list[#list + 1] = i
        end
    end
    table.sort(list, function(a, b) return a.score > b.score end)
    return list[rank]
end

local tpToCrystal

local function tpTop(scoreFn, rank, fmt)
    local i = topCrystal(scoreFn, rank)
    if not i then
        return false, "no crystal"
    end
    if tpToCrystal(i) then
        return true, string.format("#%d %s (%s)", rank, i.name, fmt(i))
    end
    return false, "teleport failed"
end

tpToCrystal = function(i)
    if not i then return false end
    return travelTo(i.inst.Position)
end

-- Gondola stops are regenerated with every map, so mine teleports read the
-- live Layout attribute instead of hardcoded coordinates.
local function gondolaStops()
    local gondola = workspace:FindFirstChild("Gondola")
    local layout = gondola and gondola:GetAttribute("Layout")
    if type(layout) ~= "string" then return {} end
    local ok, data = pcall(function()
        return HttpService:JSONDecode(layout)
    end)
    if not ok or type(data) ~= "table" or type(data.stops) ~= "table" then
        return {}
    end
    return data.stops
end

local function stopPos(name)
    if type(name) ~= "string" then return nil end
    name = name:gsub("%s*[Mm]ine$", "")
    for _, s in ipairs(gondolaStops()) do
        if not s.town and type(s.name) == "string" and s.name:lower() == name:lower() then
            local e = s.exit
            if type(e) == "table" and #e >= 3 then
                return Vector3.new(e[1], e[2], e[3])
            end
        end
    end
    return nil
end

local LOCATIONS = {
    Town = function()
        local station = findPath("Gondola/TownStation")
        return partPos(station) or Vector3.new(50.2, 12, 1473.2)
    end,
    Trader = function()
        return partPos(findPath("Map/SellSection"))
    end,
    Plot = function()
        local base = workspace:FindFirstChild("BaseCrystals")
        if not base then return nil end
        for _, c in ipairs(base:GetChildren()) do
            if c:IsA("BasePart") then
                local prompt = c:FindFirstChild("BasePrompt")
                if prompt and prompt.Enabled then return c.Position end
            end
        end
        local first = base:FindFirstChildWhichIsA("BasePart")
        return first and first.Position or nil
    end,
    ["Uncommon Mine"] = function()
        return stopPos("Uncommon")
    end,
    ["Rare Mine"] = function()
        return stopPos("Rare")
    end,
    ["Highest Crystal"] = function()
        local best
        for _, c in ipairs(crystalsFolder:GetChildren()) do
            if accessible(c) then
                if not best or c.Position.Y > best.Position.Y then best = c end
            end
        end
        return best and best.Position or nil
    end,
}

local function tpLocation(name)
    local getter = LOCATIONS[name]
    if not getter then return false end
    local pos = getter()
    if not pos then return false end
    return travelTo(pos)
end

-- Aim teleport: raycast from the cursor and jump to the crystal under it.
local function crystalUnderCursor()
    local mouse = lp:GetMouse()
    local target = mouse and mouse.Target
    if not target then return nil end
    local inst = target
    while inst and inst ~= workspace do
        if inst:IsDescendantOf(crystalsFolder) and inst:IsA("MeshPart") then
            local i = accessible(inst)
            if i then return i end
        end
        inst = inst.Parent
    end
    return nil
end

local function aimTeleport()
    local i = crystalUnderCursor()
    if not i then return false end
    return teleportTo(i.inst.Position)
end

-- "Teleport to cursor": press T to teleport wherever the mouse points.
-- UI clicks are ignored, so it never fires while using the menu.
local function cursorWorldPos()
    local mouse = lp:GetMouse()
    if not mouse or not mouse.Target then return nil end
    local hit = mouse.Hit
    if not hit then return nil end
    local pos = hit.Position
    if pos.Magnitude <= 0 then return nil end
    return pos
end

local function cursorTeleport()
    local pos = cursorWorldPos()
    if not pos then return false end
    return travelTo(pos + Vector3.new(0, 3, 0))
end

UserInputService.InputBegan:Connect(function(input, processed)
    if processed or not cfg.clickTP then return end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if input.KeyCode ~= Enum.KeyCode.T then return end
    if UserInputService:GetFocusedTextBox() then return end
    cursorTeleport()
end)

-- ============================================================
-- Cold / warmth
-- ============================================================
local function isFreezing()
    return lp:GetAttribute("IsFreezing") == true
end

local function tooCold(pos)
    local limit = num(lp:GetAttribute("ColdLimit"))
    if limit <= 0 then return false end
    return pos.Y >= (limit - (cfg.coldMargin or 15))
end

local TOWN_POS = Vector3.new(50.2, 12, 1473.2)

local function warmUp()
    stats.status = "cold: going to town"
    teleportTo(TOWN_POS)
    local deadline = os.clock() + 25
    while os.clock() < deadline do
        if not isFreezing() then
            stats.status = "warmed up"
            return true
        end
        task.wait(0.5)
    end
    stats.status = "still freezing"
    return false
end

-- ============================================================
-- Worker
-- ============================================================
local blacklist = {}
local failsStreak = 0

-- Per-crystal attempt counter; 3 failures in a row park the crystal in the
-- skip list so the worker stops wasting time on it.
local attempts = setmetatable({}, { __mode = "k" })

local function skipCrystal(inst)
    if not inst then return end
    skipped[inst] = true
    attempts[inst] = nil
    if cfg.skipAutoExclude then
        excluded[inst] = true
    end
end

local function isBlacklisted(i)
    if skipped[i.inst] or excluded[i.inst] then return true end
    local t = blacklist[i.template]
    return t and os.clock() - t < 60
end

local function pickTarget()
    local cands = {}
    for _, c in ipairs(crystalsFolder:GetChildren()) do
        local i = accessible(c)
        if i and not isBlacklisted(i) and not tpCooling(c) and rarityAtLeast(i.rarity, cfg.minRarity) and not aboveCeiling(c.Position) and not belowFloor(c.Position) then
            local d = distanceTo(c.Position)
            if d <= cfg.workerMaxDist then
                i.dist = d
                if not (cfg.considerCold and tooCold(c.Position)) then
                    cands[#cands + 1] = i
                end
            end
        end
    end
    table.sort(cands, function(a, b)
        if a.perKg ~= b.perKg then return a.perKg > b.perKg end
        return a.value > b.value
    end)
    return cands[1]
end

local function shuffle(t)
    for i = #t, 2, -1 do
        local j = math.random(i)
        t[i], t[j] = t[j], t[i]
    end
end

-- Mountain demolition: wipe the whole mountain in a fixed geometric order.
local demoState = { list = {}, index = 1, key = "" }

local function demoKey()
    return table.concat({
        cfg.demoPattern, cfg.demoAxis, cfg.demoStart,
        tostring(cfg.demoStartHeight), cfg.demoPillarOrder,
        tostring(cfg.maxAltitude),
    }, "|")
end

local function buildDemoList()
    local items = {}
    local baseY = math.huge
    for _, c in ipairs(crystalsFolder:GetChildren()) do
        local i = accessible(c)
        if i and not i.broken and not aboveCeiling(c.Position) and not belowFloor(c.Position) then
            local p = c.Position
            if p.Y < baseY then baseY = p.Y end
            items[#items + 1] = i
        end
    end
    if #items == 0 then return {} end

    local h = hrp()
    local playerPos = h and h.Position or Vector3.zero
    local cell, band = 24, 24
    local groups, order = {}, {}

    local function groupKey(p)
        if cfg.demoPattern == "Layers" then
            if cfg.demoAxis == "Vertical" then
                return string.format("Y%d", math.floor((p.Y - baseY) / band))
            end
            return string.format("X%d", math.floor(p.X / cell))
        elseif cfg.demoAxis == "Vertical" then
            return string.format("%d:%d", math.floor(p.X / cell), math.floor(p.Z / cell))
        end
        return string.format("Y%d:%d", math.floor(p.Y / band), math.floor(p.Z / cell))
    end

    for _, i in ipairs(items) do
        local p = i.inst.Position
        local k = groupKey(p)
        local g = groups[k]
        if not g then
            g = { list = {}, sum = Vector3.zero, minY = math.huge, maxY = -math.huge }
            groups[k] = g
            order[#order + 1] = g
        end
        g.list[#g.list + 1] = i
        g.sum = g.sum + p
        g.minY = math.min(g.minY, p.Y)
        g.maxY = math.max(g.maxY, p.Y)
    end

    for _, g in ipairs(order) do
        g.center = g.sum / #g.list
        g.anchorY = (cfg.demoPattern == "Layers") and g.center.Y or g.minY

        local mode = cfg.demoPillarOrder
        if cfg.demoStart == "Random" then
            mode = "Random"
        elseif cfg.demoStart == "Anywhere" then
            mode = "Nearest"
        end

        if mode == "Random" then
            shuffle(g.list)
        elseif mode == "Nearest" then
            table.sort(g.list, function(a, b)
                return (a.inst.Position - playerPos).Magnitude < (b.inst.Position - playerPos).Magnitude
            end)
        elseif cfg.demoPattern == "Pillars" and cfg.demoAxis == "Vertical" then
            if mode == "Top" then
                table.sort(g.list, function(a, b) return a.inst.Position.Y > b.inst.Position.Y end)
            else
                table.sort(g.list, function(a, b) return a.inst.Position.Y < b.inst.Position.Y end)
            end
        else
            if cfg.demoStart == "Top" then
                table.sort(g.list, function(a, b) return a.inst.Position.X > b.inst.Position.X end)
            else
                table.sort(g.list, function(a, b) return a.inst.Position.X < b.inst.Position.X end)
            end
        end
    end

    if cfg.demoStart == "Ground" then
        table.sort(order, function(a, b) return a.anchorY < b.anchorY end)
    elseif cfg.demoStart == "Top" then
        table.sort(order, function(a, b) return a.anchorY > b.anchorY end)
    elseif cfg.demoStart == "Height" then
        local target = cfg.demoStartHeight
        table.sort(order, function(a, b)
            return math.abs(a.anchorY - target) < math.abs(b.anchorY - target)
        end)
    elseif cfg.demoStart == "Random" then
        shuffle(order)
    else
        table.sort(order, function(a, b)
            return (a.center - playerPos).Magnitude < (b.center - playerPos).Magnitude
        end)
    end

    local out = {}
    for _, g in ipairs(order) do
        for _, i in ipairs(g.list) do
            out[#out + 1] = i
        end
    end
    return out
end

local function nextDemoTarget()
    local now = os.clock()
    local key = demoKey()
    if key ~= demoState.key then
        demoState.key = key
        demoState.list = buildDemoList()
        demoState.index = 1
        demoState.waitUntil = nil
    end
    if demoState.index > #demoState.list then
        if not demoState.waitUntil then
            demoState.waitUntil = now + 3
        end
        if now < demoState.waitUntil then
            return nil
        end
        demoState.list = buildDemoList()
        demoState.index = 1
        demoState.waitUntil = nil
    end
    while demoState.index <= #demoState.list do
        local i = demoState.list[demoState.index]
        demoState.index = demoState.index + 1
        if i.inst.Parent and not i.broken and not excluded[i.inst] and not skipped[i.inst] then
            return i
        end
    end
    return nil
end

local function holdEFor(seconds)
    pcall(function() vim:SendKeyEvent(true, Enum.KeyCode.E, false, game) end)
    task.wait(seconds)
    pcall(function() vim:SendKeyEvent(false, Enum.KeyCode.E, false, game) end)
end

local function mineTarget(i, coldGuard)
    local before = collectSignal
    local pos = i.inst.Position
    -- Two attempts: the game sometimes reverts a jump, and mining from the old
    -- spot would just burn the whole deadline holding E in the air.
    local arrived = teleportTo(pos)
    if not arrived then
        task.wait(0.2)
        arrived = teleportTo(pos + Vector3.new(0, 2, 0))
    end
    local root = hrp()
    if not arrived or not root or (root.Position - pos).Magnitude > 35 then
        return false, "teleport"
    end
    task.wait(cfg.instantMine and 0.05 or 0.3)
    local hits = math.max(1, math.ceil(num(i.hp) / 25))

    -- Instant mine: drive the proximity prompt natively (no manual holding).
    if cfg.instantMine then
        local prompt = i.inst:FindFirstChild("CollectPrompt")
        local deadline = os.clock() + math.min(15, hits * 1.1 + 2)
        while os.clock() < deadline do
            if coldGuard and isFreezing() then
                return false, "freezing"
            end
            if not hrp() then return false, "dead" end
            prompt = (i.inst:FindFirstChild("CollectPrompt")) or prompt
            local hold = 0.25
            if prompt then
                hold = tonumber(prompt.HoldDuration) or hold
            end
            if prompt and prompt.Enabled then
                local ok = pcall(function()
                    prompt:InputHoldBegin()
                end)
                if ok then
                    task.wait(hold + 0.02)
                    pcall(function()
                        prompt:InputHoldEnd()
                    end)
                else
                    holdEFor(hold + 0.1)
                end
            else
                holdEFor(hold + 0.1)
            end
            task.wait(0.05)
            if collectSignal > before then return true, "ok" end
            if not i.inst.Parent then return true, "gone" end
        end
        return false, "timeout"
    end

    local hold = 0.45
    local holdPrompt = i.inst:FindFirstChild("CollectPrompt")
    if holdPrompt then
        hold = tonumber(holdPrompt.HoldDuration) or hold
    end
    local deadline = os.clock() + hits * (hold + 0.5) + 2
    while os.clock() < deadline do
        if coldGuard and isFreezing() then
            pcall(function() vim:SendKeyEvent(false, Enum.KeyCode.E, false, game) end)
            return false, "freezing"
        end
        if not hrp() then return false, "dead" end
        holdEFor(hold + 0.1)
        if collectSignal > before then return true, "ok" end
        if not i.inst.Parent then return true, "gone" end
        task.wait(0.1)
    end
    return false, "timeout"
end

local sellFn = remotes:FindFirstChild("SellCrystals")

local function sellAll()
    if not sellFn then return false, "no remote" end
    local pos = partPos(findPath("Map/SellSection"))
    if not pos then return false, "no trader" end
    if not teleportTo(pos, Vector3.new(0, 3, 3)) then return false, "tp seller" end
    task.wait(0.5)
    local before = num(lp:GetAttribute("SellableValue"))
    local ok, res = pcall(function() return sellFn:InvokeServer("sell") end)
    task.wait(0.8)
    local after = num(lp:GetAttribute("SellableValue"))
    stats.backpackFull = false
    return ok and (after < before or after <= 0), tostring(res)
end

local function workerStep()
    stats.workerPulse = os.clock()
    if not cfg.workerEnabled and not cfg.demoEnabled then
            stats.status = "disabled"
        else
            local coldGuard = cfg.demoEnabled and cfg.demoCold or cfg.considerCold
            if coldGuard and isFreezing() then
                pcall(function() vim:SendKeyEvent(false, Enum.KeyCode.E, false, game) end)
                warmUp()
            else
                local sellable = num(lp:GetAttribute("SellableValue"))
                if cfg.autoSell and sellable > 0 and (stats.backpackFull or failsStreak >= 3) then
                    stats.status = "selling"
                    local ok = sellAll()
                    failsStreak = 0
                    table.clear(blacklist)
                    stats.status = ok and "sold" or "sell failed"
                else
                    local target
                    if cfg.demoEnabled then
                        local okDemo, demoRes = pcall(nextDemoTarget)
                        if okDemo then
                            target = demoRes
                        else
                            stats.status = "demolition error: " .. tostring(demoRes)
                            task.wait(1)
                        end
                    else
                        target = pickTarget()
                        if not target then
                            -- A bad streak can blacklist every template on the
                            -- mountain; one clean retry keeps the farm alive.
                            table.clear(blacklist)
                            target = pickTarget()
                        end
                    end
                    if target and coldGuard and tooCold(target.inst.Position) then
                        stats.status = "cold: skipped high crystal"
                        target = nil
                    end
                    if target then
                        stats.status = (cfg.demoEnabled and "demolition: " or "mining: ") .. target.name
                        local ok, reason = mineTarget(target, coldGuard)
                        if ok then
                            stats.status = "collected: " .. target.name
                            failsStreak = 0
                            attempts[target.inst] = nil
                        else
                            if reason == "freezing" then
                                warmUp()
                            elseif reason == "teleport" then
                                -- The game pulled the character back. Not the
                                -- crystal's fault: no blacklist, no skip counter,
                                -- but park it for a moment so the worker moves on.
                                tpCooldown[target.inst] = os.clock()
                                stats.status = "tp reverted, next target"
                                task.wait(0.4)
                            elseif reason == "dead" then
                                stats.status = "respawning, waiting"
                                attempts[target.inst] = nil
                                task.wait(1.5)
                            elseif reason ~= "gone" then
                                blacklist[target.template] = os.clock()
                                failsStreak = failsStreak + 1
                                local n = (attempts[target.inst] or 0) + 1
                                attempts[target.inst] = n
                                if n >= 3 then
                                    skipCrystal(target.inst)
                                    stats.status = "skipped 3x: " .. target.name
                                else
                                    stats.status = "failed (" .. tostring(reason) .. "): " .. target.name
                                end
                            end
                        end
                    else
                        if next(tpCooldown) then
                            stats.status = "all targets cooling down after tp reverts"
                            task.wait(1)
                        else
                            stats.status = cfg.demoEnabled and "demolition: done, rescanning" or "no accessible crystals"
                            task.wait(0.8)
                        end
                    end
                end
            end
        end
end

-- A single failed step used to kill the whole worker thread: the status text
-- froze and nothing mined until re-inject. Each step is now guarded, and a
-- stall watchdog restarts the supervisor if it ever stops ticking.
local workerPid = 0
local function startWorker()
    workerPid = workerPid + 1
    local pid = workerPid
    task.spawn(function()
        while alive() and pid == workerPid do
            local ok, err = pcall(workerStep)
            if not ok then
                stats.status = "worker error: " .. tostring(err)
                task.wait(1)
            end
            task.wait(0.4)
        end
    end)
end
startWorker()

task.spawn(function()
    while alive() do
        task.wait(5)
        local busy = cfg.workerEnabled or cfg.demoEnabled
        if busy and stats.workerPulse and os.clock() - stats.workerPulse > 180 then
            stats.workerPulse = os.clock()
            stats.status = "worker stalled, restarting"
            startWorker()
        end
    end
end)

-- ============================================================
-- Movement
-- ============================================================
local movement = { flyBV = nil, speedConn = nil, noclipSaved = {}, speedToken = 0 }

local function baseWalkSpeed()
    local base = num(lp:GetAttribute("WalkBase"))
    return base > 0 and base or 25
end

local function setSpeed(enabled, value)
    cfg.speedEnabled = enabled
    if value then cfg.speedValue = value end
    saveConfig()
    movement.speedToken = (movement.speedToken or 0) + 1
    local token = movement.speedToken
    local h = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
    if not enabled then
        if h then h.WalkSpeed = baseWalkSpeed() end
        task.spawn(function()
            -- The game may re-apply WalkSpeed right after we stop; enforce the
            -- base value for a moment so the boost does not linger.
            for _ = 1, 6 do
                if cfg.speedEnabled or movement.speedToken ~= token then return end
                local hum = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
                if hum then hum.WalkSpeed = baseWalkSpeed() end
                task.wait(0.15)
            end
        end)
        return
    end
    task.spawn(function()
        while cfg.speedEnabled and movement.speedToken == token and alive() do
            local hum = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
            if hum then hum.WalkSpeed = cfg.speedValue end
            task.wait(0.15)
        end
        if movement.speedToken ~= token then return end
        local hum = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
        if hum then hum.WalkSpeed = baseWalkSpeed() end
    end)
end

local function setJump(enabled, value)
    cfg.jumpEnabled = enabled
    cfg.jumpValue = value or cfg.jumpValue
    saveConfig()
    local h = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
    if h then
        if enabled then
            h.UseJumpPower = true
            h.JumpPower = cfg.jumpValue
        else
            h.JumpPower = 50
        end
    end
end

local function restoreNoclip()
    for part, hadCollide in pairs(movement.noclipSaved) do
        if hadCollide and part.Parent then
            pcall(function() part.CanCollide = true end)
        end
    end
    table.clear(movement.noclipSaved)
end

local function setNoclip(v)
    cfg.noclip = v
    saveConfig()
    if not v then
        restoreNoclip()
        return
    end
    task.spawn(function()
        while cfg.noclip and alive() do
            local ch = lp.Character
            if ch then
                for _, p in ipairs(ch:GetDescendants()) do
                    if p:IsA("BasePart") then
                        if movement.noclipSaved[p] == nil then
                            movement.noclipSaved[p] = p.CanCollide
                        end
                        if p.CanCollide then p.CanCollide = false end
                    end
                end
            end
            task.wait(0.2)
        end
        restoreNoclip()
    end)
end

local function setFly(v)
    cfg.fly = v
    saveConfig()
    local root = hrp()
    if v and root then
        local bv = Instance.new("BodyVelocity")
        bv.Name = "MaM2_Fly"
        bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
        bv.Velocity = Vector3.zero
        bv.Parent = root
        movement.flyBV = bv
    elseif movement.flyBV then
        pcall(function() movement.flyBV:Destroy() end)
        movement.flyBV = nil
    end
end

-- ============================================================
-- Shutdown
-- Called from the Unload button and from Window:Destroy (re-exec,
-- executor unload). Every flag goes off, loops see a dead token.
-- ============================================================
local shutdownDone = false
local function shutdown()
    if shutdownDone then return end
    shutdownDone = true

    if getgenv().MaM2Token == token then
        getgenv().MaM2Token = nil
    end

    -- Feature flags off first, so no loop restarts anything below.
    for _, key in ipairs({
        "espEnabled", "hlEnabled", "workerEnabled", "autoSell", "instantMine",
        "demoEnabled", "skipEsp", "skipAutoExclude", "clickTP",
        "speedEnabled", "jumpEnabled", "infJump", "noclip", "fly",
        "fallProtection", "fpsEnabled",
    }) do
        cfg[key] = false
    end

    pcall(restoreNoclip)
    pcall(function() setFly(false) end)
    pcall(function() setJump(false, cfg.jumpValue) end)
    pcall(function() setSpeed(false, cfg.speedValue) end)

    local hum = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
    if hum then pcall(function() hum.WalkSpeed = baseWalkSpeed() end) end
    if setfpscap then pcall(setfpscap, 240) end

    pcall(clearESP)
    pcall(clearHighlights)
    for _, hl in pairs(espState.skipped) do pcall(function() hl:Destroy() end) end
    espState.skipped = {}
    if espFolder then pcall(function() espFolder:Destroy() end) end
end

if Window then
    pcall(function() Window:OnDestroy(shutdown) end)
    -- Executor unload destroys the ScreenGui without calling Window:Destroy.
    pcall(function() Window.UIElements.Main.Destroying:Connect(shutdown) end)
end

RunService.Heartbeat:Connect(function()
    if not cfg.fly then return end
    local root = hrp()
    if not root then return end
    if not movement.flyBV or not movement.flyBV.Parent then
        local bv = Instance.new("BodyVelocity")
        bv.Name = "MaM2_Fly"
        bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
        bv.Parent = root
        movement.flyBV = bv
    end
    local cam = workspace.CurrentCamera
    local dir = Vector3.zero
    if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir = dir + cam.CFrame.LookVector end
    if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir = dir - cam.CFrame.LookVector end
    if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir = dir + cam.CFrame.RightVector end
    if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir = dir - cam.CFrame.RightVector end
    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
    if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then dir = dir - Vector3.new(0, 1, 0) end
    if dir.Magnitude > 0 then dir = dir.Unit * cfg.flySpeed end
    movement.flyBV.Velocity = dir
end)

UserInputService.JumpRequest:Connect(function()
    if not cfg.infJump then return end
    local h = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
    if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end
end)

-- The game deals fall damage on landing, so disabling ragdoll states alone is
-- not enough. Our own humanoid's health is client-authoritative: catch the drop
-- right after a fall and put the lost HP back.
local fallBound = setmetatable({}, { __mode = "k" })

local function bindFallProtection(char)
    if fallBound[char] then return end
    fallBound[char] = true
    task.spawn(function()
        local h = char:FindFirstChildWhichIsA("Humanoid") or char:WaitForChild("Humanoid", 10)
        if not h then return end
        local last = h.Health
        local airSince, landAt
        h:GetPropertyChangedSignal("Health"):Connect(function()
            local hp = h.Health
            if hp > last then
                last = hp
                return
            end
            if hp == last then return end
            local afterFall = (airSince and os.clock() - airSince > 0.8)
                or (landAt and os.clock() - landAt < 2.5)
                or h:GetState() == Enum.HumanoidStateType.FallingDown
            if cfg.fallProtection and afterFall then
                pcall(function() h.Health = last end)
                return
            end
            last = hp
        end)
        h.StateChanged:Connect(function(_, new)
            if new == Enum.HumanoidStateType.Freefall then
                airSince = os.clock()
            elseif new == Enum.HumanoidStateType.Landed
                or new == Enum.HumanoidStateType.Running
                or new == Enum.HumanoidStateType.GettingUp then
                if airSince and os.clock() - airSince > 0.8 then
                    landAt = os.clock()
                end
                airSince = nil
            end
            if cfg.fallProtection
                and (new == Enum.HumanoidStateType.FallingDown or new == Enum.HumanoidStateType.Ragdoll) then
                pcall(function() h:ChangeState(Enum.HumanoidStateType.GettingUp) end)
            end
        end)
    end)
end

task.spawn(function()
    while alive() do
        task.wait(0.2)
        local char = lp.Character
        if char then
            bindFallProtection(char)
            local h = char:FindFirstChildWhichIsA("Humanoid")
            if h and cfg.fallProtection then
                pcall(function()
                    h:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
                    h:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
                end)
                if h:GetState() == Enum.HumanoidStateType.FallingDown then
                    pcall(function() h:ChangeState(Enum.HumanoidStateType.Running) end)
                end
            end
        end
    end
end)

-- ============================================================
-- Events
-- No game events are implemented yet; the tab is intentionally empty.
-- ============================================================

-- ============================================================
-- UI: ESP
-- ============================================================
local espSection = espTab:Section({ Title = "Crystal ESP & highlight", Icon = "gem", Box = true, BoxBorder = true, Opened = false })
local espStatsLabel

espSection:Toggle({
    Title = "ESP enabled",
    Value = cfg.espEnabled,
    Callback = function(v) cfg.espEnabled = v; saveConfig() end,
})
local espRaritiesDropdown = espSection:Dropdown({
    Title = "Rarities to show",
    Desc = "ESP and highlight use this list",
    Values = RARITIES,
    Multi = true,
    SearchBarEnabled = false,
    Callback = function(values)
        if type(values) == "table" then
            cfg.espRarities = values
            cfg.espRaritiesSet = true
            saveConfig()
        end
    end,
})
if type(cfg.espRarities) == "table" and #cfg.espRarities > 0 then
    pcall(function() espRaritiesDropdown:Select(cfg.espRarities) end)
end
espSection:Button({
    Title = "Select all rarities",
    Callback = function()
        cfg.espRarities = table.clone(RARITIES)
        cfg.espRaritiesSet = true
        saveConfig()
        pcall(function() espRaritiesDropdown:Select(RARITIES) end)
    end,
})
espSection:Toggle({
    Title = "Only accessible (skip embedded)",
    Value = cfg.espOnlyAccessible,
    Callback = function(v) cfg.espOnlyAccessible = v; saveConfig() end,
})
espSection:Toggle({
    Title = "Show names",
    Value = cfg.espNames,
    Callback = function(v) cfg.espNames = v; saveConfig() end,
})
espSection:Toggle({
    Title = "Show value",
    Value = cfg.espValue,
    Callback = function(v) cfg.espValue = v; saveConfig() end,
})
espSection:Toggle({
    Title = "Show weight",
    Value = cfg.espWeight,
    Callback = function(v) cfg.espWeight = v; saveConfig() end,
})
espSection:Toggle({
    Title = "Show income on plot (/s)",
    Value = cfg.espIncome,
    Callback = function(v) cfg.espIncome = v; saveConfig() end,
})
espSection:Toggle({
    Title = "Show distance",
    Value = cfg.espDistance,
    Callback = function(v) cfg.espDistance = v; saveConfig() end,
})
espSection:Slider({
    Title = "Text size",
    Value = { Min = 50, Max = 250, Default = cfg.espScale },
    Step = 10,
    Callback = function(v) cfg.espScale = v; saveConfig() end,
})
espSection:Slider({
    Title = "Max distance",
    Value = { Min = 50, Max = 5000, Default = cfg.espMaxDist },
    Step = 25,
    Callback = function(v) cfg.espMaxDist = v; saveConfig() end,
})
espSection:Input({
    Title = "Min value",
    Value = cfg.espMinValue > 0 and formatShort(cfg.espMinValue) or "",
    Placeholder = "e.g. 500k",
    Callback = function(text)
        local parsed = parseValue(text)
        if parsed then
            cfg.espMinValue = parsed
            saveConfig()
        end
    end,
})
espStatsLabel = espSection:Paragraph({ Title = "Tracking: 0 | Shown: 0" })

local hlSection = espSection

hlSection:Toggle({
    Title = "Highlight enabled",
    Value = cfg.hlEnabled,
    Callback = function(v) cfg.hlEnabled = v; saveConfig() end,
})
hlSection:Input({
    Title = "Min value",
    Value = cfg.hlMinValue > 0 and formatShort(cfg.hlMinValue) or "",
    Placeholder = "e.g. 1m",
    Callback = function(text)
        local parsed = parseValue(text)
        if parsed then
            cfg.hlMinValue = parsed
            saveConfig()
        end
    end,
})
hlSection:Slider({
    Title = "Weight from",
    Value = { Min = 0, Max = 2000, Default = cfg.hlWeightMin },
    Step = 5,
    Callback = function(v) cfg.hlWeightMin = v; saveConfig() end,
})
hlSection:Slider({
    Title = "Weight to (0 = any)",
    Value = { Min = 0, Max = 2000, Default = cfg.hlWeightMax },
    Step = 5,
    Callback = function(v) cfg.hlWeightMax = v; saveConfig() end,
})

-- ============================================================
-- UI: Teleports
-- ============================================================
local topSection = teleportsTab:Section({ Title = "Top crystals", Icon = "trophy", Box = true, BoxBorder = true, Opened = false })

local function valueFmt(i) return formatShort(i.value) .. "$" end
local function weightFmt(i) return string.format("%.1fkg", i.weight) end
local function perKgFmt(i) return formatShort(i.perKg) .. "$/kg" end

for rank = 1, 3 do
    topSection:Button({
        Title = string.format("Top %d value", rank),
        Callback = function() tpTop(function(i) return i.value end, rank, valueFmt) end,
    })
end
topSection:Divider()
for rank = 1, 3 do
    topSection:Button({
        Title = string.format("Top %d weight", rank),
        Callback = function() tpTop(function(i) return i.weight end, rank, weightFmt) end,
    })
end
topSection:Divider()
for rank = 1, 3 do
    topSection:Button({
        Title = string.format("Top %d value/kg", rank),
        Callback = function() tpTop(function(i) return i.perKg end, rank, perKgFmt) end,
    })
end

local tpSection = teleportsTab:Section({ Title = "Locations", Icon = "crosshair", Box = true, BoxBorder = true, Opened = false })
for _, name in ipairs({ "Town", "Trader", "Plot", "Highest Crystal" }) do
    tpSection:Button({
        Title = "TP " .. name,
        Callback = function() tpLocation(name) end,
    })
end
tpSection:Button({
    Title = "TP to aimed crystal",
    Callback = function() aimTeleport() end,
})

-- Mine stops come from the gondola layout and change with every map.
local mineSection = teleportsTab:Section({ Title = "Mines (gondola stops)", Icon = "mountain", Box = true, BoxBorder = true, Opened = false })
local stopNames = {}

local function refreshStops()
    table.clear(stopNames)
    for _, s in ipairs(gondolaStops()) do
        if not s.town and type(s.name) == "string" and s.name ~= "" then
            stopNames[#stopNames + 1] = s.name
        end
    end
    if #stopNames == 0 then
        stopNames[1] = "Uncommon"
    end
end
refreshStops()

local function selectedStop()
    local name = cfg.tpStop
    for _, n in ipairs(stopNames) do
        if n == name then return name end
    end
    return stopNames[1]
end

local mineDropdown = mineSection:Dropdown({
    Title = "Mine stop",
    Desc = "Stops of this map's gondola",
    Values = stopNames,
    Value = selectedStop(),
    Callback = function(v)
        if type(v) == "string" then
            cfg.tpStop = v
            saveConfig()
        end
    end,
})

mineSection:Button({
    Title = "TP to selected mine",
    Callback = function()
        local name = selectedStop()
        if not name then return end
        local pos = stopPos(name)
        if pos then
            travelTo(pos)
        end
    end,
})
mineSection:Button({
    Title = "Refresh mine list",
    Callback = function()
        refreshStops()
        pcall(function()
            mineDropdown:Refresh(stopNames)
            mineDropdown:Select(selectedStop())
        end)
    end,
})

-- ============================================================
-- UI: Autofarm
-- ============================================================
local farmSection = farmTab:Section({ Title = "Autofarm Crystals", Icon = "gem", Box = true, BoxBorder = true, Opened = false })
local statusLabel

local workerToggle = farmSection:Toggle({
    Title = "Worker enabled",
    Value = cfg.workerEnabled,
    Callback = function(v) cfg.workerEnabled = v; saveConfig() end,
})
farmSection:Toggle({
    Title = "Auto sell when backpack full",
    Value = cfg.autoSell,
    Callback = function(v) cfg.autoSell = v; saveConfig() end,
})
farmSection:Toggle({
    Title = "Consider cold (retreat to town)",
    Desc = "Avoids freezing at high altitude",
    Value = cfg.considerCold,
    Callback = function(v) cfg.considerCold = v; saveConfig() end,
})
farmSection:Dropdown({
    Title = "Minimum rarity",
    Values = RARITIES,
    Value = cfg.minRarity,
    Callback = function(v) cfg.minRarity = v; saveConfig() end,
})
farmSection:Slider({
    Title = "Search radius",
    Value = { Min = 100, Max = 8000, Default = cfg.workerMaxDist },
    Step = 50,
    Callback = function(v) cfg.workerMaxDist = v; saveConfig() end,
})
farmSection:Slider({
    Title = "Cold margin (studs below limit)",
    Value = { Min = 0, Max = 100, Default = cfg.coldMargin },
    Step = 5,
    Callback = function(v) cfg.coldMargin = v; saveConfig() end,
})
farmSection:Slider({
    Title = "Max altitude (0 = off)",
    Desc = "Ignore crystals above this height (bugged sky crystals)",
    Value = { Min = 0, Max = 2000, Default = cfg.maxAltitude },
    Step = 25,
    Callback = function(v) cfg.maxAltitude = v; saveConfig() end,
})
farmSection:Slider({
    Title = "Min altitude",
    Desc = "Ignore crystals below this height (under the map)",
    Value = { Min = -500, Max = 500, Default = cfg.minAltitude },
    Step = 5,
    Callback = function(v) cfg.minAltitude = v; saveConfig() end,
})
farmSection:Toggle({
    Title = "Instant mine",
    Desc = "Fire the mining prompt directly instead of holding E",
    Value = cfg.instantMine,
    Callback = function(v) cfg.instantMine = v; saveConfig() end,
})
statusLabel = farmSection:Paragraph({ Title = "Status: idle" })
farmSection:Button({
    Title = "Sell now",
    Callback = function()
        local ok, res = sellAll()
        statusLabel:SetTitle("Sell: " .. tostring(ok) .. " " .. tostring(res))
    end,
})
farmSection:Button({
    Title = "Restart worker",
    Desc = "Clear blacklist and TP cooldowns, relaunch the farming loop",
    Callback = function()
        table.clear(blacklist)
        table.clear(tpCooldown)
        table.clear(attempts)
        failsStreak = 0
        startWorker()
        statusLabel:SetTitle("Status: worker restarted")
    end,
})

local farmInfo = farmTab:Section({ Title = "Cold info", Icon = "snowflake", Box = true, BoxBorder = true, Opened = false })
local coldLabel = farmInfo:Paragraph({ Title = "Warmth: --" })
farmInfo:Button({
    Title = "Update cold info",
    Callback = function()
        coldLabel:SetTitle(string.format("Freezing: %s | Cold limit: %s | Warmth lvl: %s",
            tostring(isFreezing()), tostring(num(lp:GetAttribute("ColdLimit"))), tostring(num(lp:GetAttribute("WarmthLevel")))))
    end,
})

-- ============================================================
-- UI: Demolition & skipped crystals
-- ============================================================
local demoSection = farmTab:Section({ Title = "Mountain demolition", Icon = "mountain", Box = true, BoxBorder = true, Opened = false })
local demoHeightSlider

local function refreshHeightVisibility()
    if not demoHeightSlider then return end
    local frame = demoHeightSlider.SliderFrame or demoHeightSlider.ElementFrame
    if type(frame) == "table" then
        frame = frame.ElementFrame
    end
    if typeof(frame) == "Instance" and frame:IsA("GuiObject") then
        pcall(function() frame.Visible = (cfg.demoStart == "Height") end)
    end
end

demoSection:Toggle({
    Title = "Demolition mode",
    Desc = "Wipe the whole mountain in a geometric order (worker must be on)",
    Value = cfg.demoEnabled,
    Callback = function(v)
        cfg.demoEnabled = v
        saveConfig()
    end,
})
demoSection:Dropdown({
    Title = "Pattern",
    Desc = "Pillars = columns/tunnels, layers = slices",
    Values = { "Pillars", "Layers" },
    Value = cfg.demoPattern,
    Callback = function(v) cfg.demoPattern = v; saveConfig() end,
})
demoSection:Dropdown({
    Title = "Axis",
    Desc = "Vertical = pillars, horizontal = tunnels",
    Values = { "Vertical", "Horizontal" },
    Value = cfg.demoAxis,
    Callback = function(v) cfg.demoAxis = v; saveConfig() end,
})
demoSection:Dropdown({
    Title = "Start from",
    Values = { "Ground", "Top", "Anywhere", "Height", "Random" },
    Value = cfg.demoStart,
    Callback = function(v) cfg.demoStart = v; saveConfig(); refreshHeightVisibility() end,
})
demoHeightSlider = demoSection:Slider({
    Title = "Start height",
    Value = { Min = 0, Max = 800, Default = cfg.demoStartHeight },
    Step = 5,
    Callback = function(v) cfg.demoStartHeight = v; saveConfig() end,
})
demoSection:Dropdown({
    Title = "Inside pillar",
    Desc = "Bottom / top / random / nearest height",
    Values = { "Bottom", "Top", "Random", "Nearest" },
    Value = cfg.demoPillarOrder,
    Callback = function(v) cfg.demoPillarOrder = v; saveConfig() end,
})
demoSection:Toggle({
    Title = "Cold protection",
    Desc = "Warm up in town and skip freezing crystals",
    Value = cfg.demoCold,
    Callback = function(v) cfg.demoCold = v; saveConfig() end,
})
refreshHeightVisibility()

local skipSection = farmTab:Section({ Title = "Skipped crystals", Icon = "triangle-alert", Box = true, BoxBorder = true, Opened = false })
local skipLabel = skipSection:Paragraph({ Title = "Skipped: 0 | excluded: 0" })

local function countKeys(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

skipSection:Toggle({
    Title = "ESP for skipped",
    Desc = "Red outlines for crystals the worker gave up on",
    Value = cfg.skipEsp,
    Callback = function(v) cfg.skipEsp = v; saveConfig() end,
})
skipSection:Toggle({
    Title = "Auto-exclude skipped",
    Desc = "Script ignores them immediately",
    Value = cfg.skipAutoExclude,
    Callback = function(v) cfg.skipAutoExclude = v; saveConfig() end,
})
skipSection:Button({
    Title = "Exclude skipped crystals",
    Callback = function()
        for inst in pairs(skipped) do excluded[inst] = true end
        table.clear(skipped)
        skipLabel:SetTitle(string.format("Skipped: %d | excluded: %d", countKeys(skipped), countKeys(excluded)))
    end,
})
skipSection:Button({
    Title = "Clear skipped list",
    Callback = function()
        table.clear(skipped)
        table.clear(attempts)
        skipLabel:SetTitle(string.format("Skipped: %d | excluded: %d", countKeys(skipped), countKeys(excluded)))
    end,
})
skipSection:Button({
    Title = "Clear exclusions",
    Callback = function()
        table.clear(excluded)
        skipLabel:SetTitle(string.format("Skipped: %d | excluded: %d", countKeys(skipped), countKeys(excluded)))
    end,
})

-- ============================================================
-- UI: Movement
-- ============================================================
local moveSection = moveTab:Section({ Title = "Movement", Icon = "zap", Box = true, BoxBorder = true, Opened = false })
moveSection:Toggle({
    Title = "Speed boost",
    Value = cfg.speedEnabled,
    Callback = function(v) setSpeed(v) end,
})
moveSection:Slider({
    Title = "Speed",
    Value = { Min = 16, Max = 300, Default = cfg.speedValue },
    Step = 1,
    Callback = function(v) if cfg.speedEnabled then setSpeed(true, v) else cfg.speedValue = v; saveConfig() end end,
})
moveSection:Divider()
moveSection:Toggle({
    Title = "Custom jump",
    Value = cfg.jumpEnabled,
    Callback = function(v) setJump(v) end,
})
moveSection:Slider({
    Title = "Jump power",
    Value = { Min = 50, Max = 300, Default = cfg.jumpValue },
    Step = 5,
    Callback = function(v) setJump(cfg.jumpEnabled, v) end,
})
moveSection:Toggle({
    Title = "Infinite jump",
    Value = cfg.infJump,
    Callback = function(v) cfg.infJump = v; saveConfig() end,
})
moveSection:Divider()
moveSection:Toggle({
    Title = "Noclip",
    Value = cfg.noclip,
    Callback = function(v) setNoclip(v) end,
})
moveSection:Toggle({
    Title = "Fly",
    Value = cfg.fly,
    Callback = function(v) setFly(v) end,
})
moveSection:Slider({
    Title = "Fly speed",
    Value = { Min = 20, Max = 300, Default = cfg.flySpeed },
    Step = 5,
    Callback = function(v) cfg.flySpeed = v; saveConfig() end,
})
moveSection:Divider()
moveSection:Toggle({
    Title = "TP to cursor (T)",
    Desc = "Press T to teleport wherever the mouse points",
    Value = cfg.clickTP,
    Callback = function(v) cfg.clickTP = v; saveConfig() end,
})
moveSection:Slider({
    Title = "TP speed",
    Desc = "Long trips walk at this speed; lower it if the game pulls you back",
    Value = { Min = 10, Max = 300, Default = cfg.tpSpeed },
    Step = 5,
    Callback = function(v) cfg.tpSpeed = v; saveConfig() end,
})

local protectSection = moveTab:Section({ Title = "Protection", Icon = "shield", Box = true, BoxBorder = true, Opened = false })
protectSection:Toggle({
    Title = "Fall protection",
    Desc = "No ragdoll / fall damage on landing",
    Value = cfg.fallProtection,
    Callback = function(v) cfg.fallProtection = v; saveConfig() end,
})

-- ============================================================
-- UI: Events
-- Nothing to place here yet.
-- ============================================================

-- ============================================================
-- UI: Settings
-- ============================================================
local setSection = settingsTab:Section({ Title = "Menu", Icon = "wrench", Box = true, BoxBorder = true, Opened = false })
local menuKeyElement = setSection:Keybind({
    Title = "Menu keybind",
    Value = cfg.menuKey,
    Callback = function() end,
})

local themeNames = {}
pcall(function()
    for name in pairs(WindUI.Themes or {}) do
        themeNames[#themeNames + 1] = name
    end
end)
table.sort(themeNames)
if #themeNames > 0 then
    setSection:Dropdown({
        Title = "Theme",
        Values = themeNames,
        Value = cfg.theme,
        Callback = function(v)
            cfg.theme = v
            saveConfig()
            pcall(function() WindUI:SetTheme(v) end)
        end,
    })
end

local cfgSection = settingsTab:Section({ Title = "Configuration", Icon = "folder-cog", Box = true, BoxBorder = true, Opened = false })
cfgSection:Paragraph({ Title = "Settings are not saved automatically. Press Save settings to keep the current values for the next launch." })
cfgSection:Paragraph({ Title = "Config: " .. CONFIG_PATH })
cfgSection:Button({
    Title = "Save settings",
    Callback = function()
        writeConfig()
        WindUI:Notify({ Title = "Saved", Content = "Settings written to " .. CONFIG_PATH, Duration = 4 })
    end,
})
cfgSection:Button({
    Title = "Forget saved settings",
    Callback = function()
        pcall(function() if delfile and isfile(CONFIG_PATH) then delfile(CONFIG_PATH) end end)
        WindUI:Notify({ Title = "Forgotten", Content = "Saved config removed. Restart to load defaults.", Duration = 4 })
    end,
})

-- WindUI Keybind does not fire on key change, so poll the value.
task.spawn(function()
    while alive() do
        task.wait(0.25)
        local name = menuKeyElement and menuKeyElement.Value
        if type(name) == "string" and name ~= cfg.menuKey then
            local code = keyCodeOf(name)
            if code then
                cfg.menuKey = name
                saveConfig()
                pcall(function() Window:SetToggleKey(code) end)
            end
        end
    end
end)

-- ============================================================
-- UI: Other
-- ============================================================
local otherSection = otherTab:Section({ Title = "Performance", Icon = "gauge", Box = true, BoxBorder = true, Opened = false })
otherSection:Toggle({
    Title = "FPS boost",
    Value = cfg.fpsEnabled,
    Callback = function(v)
        cfg.fpsEnabled = v
        saveConfig()
        if setfpscap then
            pcall(setfpscap, v and cfg.fpsCap or 240)
        end
    end,
})
otherSection:Input({
    Title = "FPS cap",
    Value = tostring(cfg.fpsCap),
    Placeholder = "240",
    Callback = function(text)
        local cap = tonumber(text)
        if cap and cap >= 30 and cap <= 1000 then
            cfg.fpsCap = cap
            saveConfig()
            if cfg.fpsEnabled and setfpscap then pcall(setfpscap, cap) end
        end
    end,
})
otherSection:Divider()
otherSection:Button({
    Title = "Unload script",
    Callback = function()
        pcall(shutdown)
        pcall(function() Window:Destroy() end)
    end,
})

-- ============================================================
-- UI: Debug
-- ============================================================
local debugSection = debugTab:Section({ Title = "Diagnostics", Icon = "bug", Box = true, BoxBorder = true, Opened = false })
local debugOut = debugSection:Paragraph({ Title = "..." })

local function dbg(text)
    debugOut:SetTitle(tostring(text))
end

debugSection:Button({
    Title = "Nearest accessible",
    Callback = function()
        local best, bd
        for _, c in ipairs(crystalsFolder:GetChildren()) do
            local i = accessible(c)
            if i then
                local d = distanceTo(c.Position)
                if d < (bd or math.huge) then best, bd = i, d end
            end
        end
        if best then
            dbg(string.format("%s (%s) %s$ %.1fkg HP=%d/%d dist=%.0f",
                best.name, best.rarity, formatShort(best.value), best.weight, best.hp, best.maxHp, bd))
        else
            dbg("no accessible crystals")
        end
    end,
})
debugSection:Button({
    Title = "Test E on nearest",
    Callback = function()
        local best, bd
        for _, c in ipairs(crystalsFolder:GetChildren()) do
            local i = accessible(c)
            if i then
                local d = distanceTo(c.Position)
                if d < (bd or math.huge) then best, bd = i, d end
            end
        end
        if not best then dbg("no target") return end
        local before = collectSignal
        teleportTo(best.inst.Position)
        task.wait(0.5)
        holdEFor(1.2)
        task.wait(0.8)
        dbg("E test: collected=" .. tostring(collectSignal > before) .. " (" .. best.name .. ")")
    end,
})
debugSection:Button({
    Title = "Dump crystals to file",
    Callback = function()
        refreshIncome()
        local lines = {}
        for _, c in ipairs(crystalsFolder:GetChildren()) do
            local i = info(c)
            if i then
                lines[#lines + 1] = string.format("%s | %s | %d$ | %.1fkg | %d$/kg | income=%s | HP %d/%d | embedded=%s | broken=%s",
                    i.template, i.rarity, i.value, i.weight, i.perKg,
                    incomeOf(i.value) and string.format("%.3f", incomeOf(i.value)) or "--",
                    i.hp, i.maxHp, tostring(i.embedded), tostring(i.broken))
            end
        end
        pcall(writefile, "MaM2_crystals.txt", table.concat(lines, "\n"))
        dbg("saved MaM2_crystals.txt (" .. #lines .. ")")
    end,
})
debugSection:Button({
    Title = "Dump base crystals",
    Callback = function()
        local folder = workspace:FindFirstChild("BaseCrystals")
        if not folder then dbg("no BaseCrystals") return end
        local lines = { "BankRate=" .. tostring(lp:GetAttribute("BankRate")), "Count=" .. tostring(#folder:GetChildren()) }
        for _, c in ipairs(folder:GetChildren()) do
            local attrs = {}
            for k, v in pairs(c:GetAttributes()) do
                attrs[#attrs + 1] = k .. "=" .. tostring(v)
            end
            lines[#lines + 1] = c.Name .. " :: " .. table.concat(attrs, ", ")
        end
        pcall(writefile, "MaM2_basecrystals.txt", table.concat(lines, "\n"))
        dbg("saved MaM2_basecrystals.txt (" .. #lines .. ")")
    end,
})
debugSection:Button({
    Title = "Dump BackpackCatalog",
    Callback = function()
        local cat = RS:FindFirstChild("BackpackCatalog")
        if not cat then dbg("BackpackCatalog not found") return end
        local ok, data = pcall(require, cat)
        if not ok then dbg("require failed: " .. tostring(data)) return end
        local okEnc, encoded = pcall(function() return HttpService:JSONEncode(data) end)
        if okEnc then
            pcall(writefile, "MaM2_backpack.json", encoded)
            dbg("saved MaM2_backpack.json (" .. #encoded .. " bytes)")
        else
            dbg("encode failed: " .. tostring(encoded))
        end
    end,
})
debugSection:Button({
    Title = "Sell (test)",
    Callback = function()
        local ok, res = sellAll()
        dbg("sell ok=" .. tostring(ok) .. " " .. tostring(res))
    end,
})
debugSection:Button({
    Title = "Statistics",
    Callback = function()
        dbg(string.format("collected=%d coins=%d(+%d) kg=%.1f sellable=%d status=%s",
            stats.collected, num(lp:GetAttribute("Coins")), num(lp:GetAttribute("Coins")) - stats.coinsStart,
            num(lp:GetAttribute("CarriedKg")), num(lp:GetAttribute("SellableValue")), stats.status))
    end,
})

-- ============================================================
-- UI loops
-- ============================================================
task.spawn(function()
    while alive() do
        task.wait(0.5)
        pcall(function()
            statusLabel:SetTitle("Status: " .. stats.status)
            local total = #crystalsFolder:GetChildren()
            espStatsLabel:SetTitle(string.format("Tracking: %d | Shown: %d", total, espShown))
            skipLabel:SetTitle(string.format("Skipped: %d | excluded: %d", countKeys(skipped), countKeys(excluded)))
        end)
    end
end)

getgenv().MaM2 = {
    window = Window,
    cfg = cfg,
    stats = stats,
    income = incomeCache,
    teleportTo = teleportTo,
    sellAll = sellAll,
    unload = shutdown,
}
