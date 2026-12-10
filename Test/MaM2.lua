--[[
    Mine a Mountain 2 — script by Skeltx
    v0.2 (dev)
    Features: crystal ESP (value/weight/income), teleports, autofarm, movement, events, settings.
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
    espNames = false,
    espValue = false,
    espWeight = false,
    espIncome = false,
    espDistance = true,
    espScale = 100,
    espMaxDist = 500,
    espMinValue = 0,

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
    considerCold = true,
    coldMargin = 15,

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

    -- Events
    autoChests = false,
    autoGifts = false,

    -- Other
    fpsEnabled = false,
    fpsCap = 240,

    -- Menu
    menuKey = "RightControl",
    theme = "Dark",
}

local function saveConfig()
    pcall(function()
        if makefolder then pcall(makefolder, "MaM2") end
        if writefile then writefile(CONFIG_PATH, HttpService:JSONEncode(cfg)) end
    end)
end

local function loadConfig()
    pcall(function()
        if isfile and readfile and isfile(CONFIG_PATH) then
            local data = HttpService:JSONDecode(readfile(CONFIG_PATH))
            if type(data) == "table" then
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

local function teleportTo(pos, offset)
    local h = hrp()
    if not h then return false end
    offset = offset or Vector3.new(0, 3, 0)
    local ok = pcall(function() h.CFrame = CFrame.new(pos + offset) end)
    task.wait(0.4)
    local h2 = hrp()
    return ok and h2 ~= nil and (h2.Position - pos).Magnitude < 16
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

local espState = { billboards = {}, highlights = {} }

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
    local list = cfg.hlRarities
    if type(list) ~= "table" or #list == 0 then return false end
    for _, r in ipairs(list) do
        if r == i.rarity then return true end
    end
    return false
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
                local i = accessible(c)
                if i and i.value >= (cfg.espMinValue or 0) then
                    local d = distanceTo(c.Position)
                    if d <= cfg.espMaxDist then
                        i.dist = d
                        list[#list + 1] = i
                    end
                end
            end
            table.sort(list, function(a, b) return a.dist < b.dist end)
            for idx = 1, math.min(#list, 140) do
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
            espShown = math.min(#list, 140)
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
    end
end)

-- ============================================================
-- Teleports
-- ============================================================
local function topCrystal(scoreFn, rank)
    local list = {}
    for _, c in ipairs(crystalsFolder:GetChildren()) do
        local i = accessible(c)
        if i and not i.broken then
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
    return teleportTo(i.inst.Position)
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
        return Vector3.new(2, 121, 1187.2)
    end,
    ["Rare Mine"] = function()
        return Vector3.new(-31.2, 317, 990)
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
    return teleportTo(pos)
end

-- Aim teleport: raycast from the cursor and jump to the crystal under it.
local function aimTeleport()
    local mouse = lp:GetMouse()
    local target = mouse and mouse.Target
    if not target then return false end
    local inst = target
    while inst and inst ~= workspace do
        if inst:IsDescendantOf(crystalsFolder) and inst:IsA("MeshPart") then
            local i = accessible(inst)
            if i then
                return teleportTo(inst.Position)
            end
        end
        inst = inst.Parent
    end
    return false
end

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

local function isBlacklisted(i)
    local t = blacklist[i.template]
    return t and os.clock() - t < 60
end

local function pickTarget()
    local cands = {}
    for _, c in ipairs(crystalsFolder:GetChildren()) do
        local i = accessible(c)
        if i and not isBlacklisted(i) and rarityAtLeast(i.rarity, cfg.minRarity) then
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

local function holdEFor(seconds)
    pcall(function() vim:SendKeyEvent(true, Enum.KeyCode.E, false, game) end)
    task.wait(seconds)
    pcall(function() vim:SendKeyEvent(false, Enum.KeyCode.E, false, game) end)
end

local function mineTarget(i)
    local before = collectSignal
    if not teleportTo(i.inst.Position) then return false, "teleport" end
    task.wait(0.3)
    local hits = math.max(1, math.ceil(num(i.hp) / 25))
    local deadline = os.clock() + hits * 0.9 + 1.5
    while os.clock() < deadline do
        if cfg.considerCold and isFreezing() then
            pcall(function() vim:SendKeyEvent(false, Enum.KeyCode.E, false, game) end)
            return false, "freezing"
        end
        holdEFor(0.45)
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

local workerLoop = task.spawn(function()
    while alive() do
        task.wait(0.4)
        if not cfg.workerEnabled then
            stats.status = "disabled"
        else
            if cfg.considerCold and isFreezing() then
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
                    local target = pickTarget()
                    if target then
                        stats.status = "mining: " .. target.name
                        local ok, reason = mineTarget(target)
                        if ok then
                            stats.status = "collected: " .. target.name
                            failsStreak = 0
                        else
                            if reason == "freezing" then
                                warmUp()
                            else
                                blacklist[target.template] = os.clock()
                                failsStreak = failsStreak + 1
                                stats.status = "failed (" .. tostring(reason) .. "): " .. target.name
                            end
                        end
                    else
                        stats.status = "no accessible crystals"
                        task.wait(0.8)
                    end
                end
            end
        end
    end
end)

-- ============================================================
-- Movement
-- ============================================================
local movement = { flyBV = nil, speedConn = nil }

local function setSpeed(enabled, value)
    cfg.speedEnabled = enabled
    cfg.speedValue = value or cfg.speedValue
    saveConfig()
    task.spawn(function()
        while cfg.speedEnabled and alive() do
            local h = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
            if h then h.WalkSpeed = cfg.speedValue end
            task.wait(0.2)
        end
        local h = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
        if h then h.WalkSpeed = num(lp:GetAttribute("WalkBase")) > 0 and num(lp:GetAttribute("WalkBase")) or 25 end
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

local function setNoclip(v)
    cfg.noclip = v
    saveConfig()
    task.spawn(function()
        while cfg.noclip and alive() do
            local ch = lp.Character
            if ch then
                for _, p in ipairs(ch:GetDescendants()) do
                    if p:IsA("BasePart") and p.CanCollide then p.CanCollide = false end
                end
            end
            task.wait(0.2)
        end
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

task.spawn(function()
    while alive() do
        task.wait(0.2)
        if cfg.fallProtection then
            local h = lp.Character and lp.Character:FindFirstChildWhichIsA("Humanoid")
            if h then
                pcall(function()
                    h:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
                    h:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
                end)
                if h:GetState() == Enum.HumanoidStateType.FallingDown then
                    h:ChangeState(Enum.HumanoidStateType.Running)
                end
            end
        end
    end
end)

-- ============================================================
-- Events: chests & gifts
-- ============================================================
local function firePrompt(prompt)
    if not prompt or not prompt.Enabled then return false end
    if fireproximityprompt then
        return pcall(fireproximityprompt, prompt)
    end
    return pcall(function()
        prompt:InputHoldBegin()
        task.wait(prompt.HoldDuration)
        prompt:InputHoldEnd()
    end)
end

local function fireNearestPrompts(folder, maxDist)
    if not folder then return 0 end
    local fired = 0
    for _, obj in ipairs(folder:GetDescendants()) do
        if obj:IsA("ProximityPrompt") and obj.Enabled then
            local parent = obj.Parent
            local pos = parent and parent:IsA("BasePart") and parent.Position
            if pos and distanceTo(pos) <= maxDist then
                if firePrompt(obj) then fired = fired + 1 end
            end
        end
    end
    return fired
end

task.spawn(function()
    while alive() do
        task.wait(1)
        if cfg.autoChests then
            pcall(function() fireNearestPrompts(workspace:FindFirstChild("Chests"), 12) end)
        end
        if cfg.autoGifts then
            pcall(function()
                for _, obj in ipairs(workspace:GetChildren()) do
                    if obj:IsA("Model") then
                        local prompt = obj:FindFirstChild("GiftPrompt", true)
                        if prompt and prompt.Enabled and obj:FindFirstChild("HumanoidRootPart") then
                            local pos = obj.HumanoidRootPart.Position
                            if distanceTo(pos) <= 12 then firePrompt(prompt) end
                        end
                    end
                end
            end)
        end
    end
end)

-- ============================================================
-- UI: ESP
-- ============================================================
local espSection = espTab:Section({ Title = "Crystal ESP", Icon = "gem", Box = true, BoxBorder = true, Opened = true })
local espStatsLabel

espSection:Toggle({
    Title = "ESP enabled",
    Value = cfg.espEnabled,
    Callback = function(v) cfg.espEnabled = v; saveConfig() end,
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

local hlSection = espTab:Section({ Title = "Highlight filter", Icon = "highlighter", Box = true, BoxBorder = true, Opened = true })
local hlDropdown

hlSection:Toggle({
    Title = "Highlight enabled",
    Value = cfg.hlEnabled,
    Callback = function(v) cfg.hlEnabled = v; saveConfig() end,
})
hlDropdown = hlSection:Dropdown({
    Title = "Rarities to highlight",
    Values = RARITIES,
    Multi = true,
    SearchBarEnabled = false,
    Callback = function(values)
        if type(values) == "table" then
            cfg.hlRarities = values
            saveConfig()
        end
    end,
})
if type(cfg.hlRarities) == "table" and #cfg.hlRarities > 0 then
    pcall(function() hlDropdown:Select(cfg.hlRarities) end)
end
hlSection:Button({
    Title = "Select all rarities",
    Callback = function()
        cfg.hlRarities = table.clone(RARITIES)
        saveConfig()
        pcall(function() hlDropdown:Select(RARITIES) end)
    end,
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

local incomeSection = espTab:Section({ Title = "Plot income", Icon = "coins", Box = true, BoxBorder = true, Opened = true })
local incomeLabel = incomeSection:Paragraph({ Title = "Bank rate: --" })
incomeSection:Button({
    Title = "Refresh income data",
    Callback = function()
        local factor, sum, rate = refreshIncome(), incomeCache.sum, incomeCache.rate
        incomeLabel:SetTitle(string.format("Bank rate: %s/s | base value: %s | factor: %s",
            formatShort(rate), formatShort(sum), factor and string.format("%.6f", factor) or "--"))
    end,
})

-- ============================================================
-- UI: Teleports
-- ============================================================
local topSection = teleportsTab:Section({ Title = "Top crystals", Icon = "trophy", Box = true, BoxBorder = true, Opened = true })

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

local tpSection = teleportsTab:Section({ Title = "Locations", Icon = "crosshair", Box = true, BoxBorder = true, Opened = true })
for _, name in ipairs({ "Town", "Trader", "Plot", "Uncommon Mine", "Rare Mine", "Highest Crystal" }) do
    tpSection:Button({
        Title = "TP " .. name,
        Callback = function() tpLocation(name) end,
    })
end
tpSection:Divider()
tpSection:Button({
    Title = "TP to aimed crystal",
    Callback = function() aimTeleport() end,
})

-- ============================================================
-- UI: Autofarm
-- ============================================================
local farmSection = farmTab:Section({ Title = "Autofarm Crystals", Icon = "gem", Box = true, BoxBorder = true, Opened = true })
local statusLabel

farmSection:Toggle({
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
statusLabel = farmSection:Paragraph({ Title = "Status: idle" })
farmSection:Button({
    Title = "Sell now",
    Callback = function()
        local ok, res = sellAll()
        statusLabel:SetTitle("Sell: " .. tostring(ok) .. " " .. tostring(res))
    end,
})

local farmInfo = farmTab:Section({ Title = "Cold info", Icon = "snowflake", Box = true, BoxBorder = true, Opened = true })
local coldLabel = farmInfo:Paragraph({ Title = "Warmth: --" })
farmInfo:Button({
    Title = "Update cold info",
    Callback = function()
        coldLabel:SetTitle(string.format("Freezing: %s | Cold limit: %s | Warmth lvl: %s",
            tostring(isFreezing()), tostring(num(lp:GetAttribute("ColdLimit"))), tostring(num(lp:GetAttribute("WarmthLevel")))))
    end,
})

-- ============================================================
-- UI: Movement
-- ============================================================
local moveSection = moveTab:Section({ Title = "Movement", Icon = "zap", Box = true, BoxBorder = true, Opened = true })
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

local protectSection = moveTab:Section({ Title = "Protection", Icon = "shield", Box = true, BoxBorder = true, Opened = true })
protectSection:Toggle({
    Title = "Fall protection",
    Desc = "No ragdoll / fall damage on landing",
    Value = cfg.fallProtection,
    Callback = function(v) cfg.fallProtection = v; saveConfig() end,
})

-- ============================================================
-- UI: Events
-- ============================================================
local eventSection = eventsTab:Section({ Title = "Auto collect", Icon = "calendar", Box = true, BoxBorder = true, Opened = true })
eventSection:Toggle({
    Title = "Auto chests",
    Value = cfg.autoChests,
    Callback = function(v) cfg.autoChests = v; saveConfig() end,
})
eventSection:Toggle({
    Title = "Auto gifts",
    Value = cfg.autoGifts,
    Callback = function(v) cfg.autoGifts = v; saveConfig() end,
})
eventSection:Paragraph({ Title = "Chests and gift prompts are opened automatically when nearby." })

-- ============================================================
-- UI: Settings
-- ============================================================
local setSection = settingsTab:Section({ Title = "Menu", Icon = "wrench", Box = true, BoxBorder = true, Opened = true })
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

local cfgSection = settingsTab:Section({ Title = "Configuration", Icon = "folder-cog", Box = true, BoxBorder = true, Opened = true })
cfgSection:Paragraph({ Title = "Config: " .. CONFIG_PATH })
cfgSection:Button({
    Title = "Reset config",
    Callback = function()
        pcall(function() if delfile and isfile(CONFIG_PATH) then delfile(CONFIG_PATH) end end)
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
local otherSection = otherTab:Section({ Title = "Performance", Icon = "gauge", Box = true, BoxBorder = true, Opened = true })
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
        getgenv().MaM2Token = nil
        pcall(function() Window:Destroy() end)
    end,
})

-- ============================================================
-- UI: Debug
-- ============================================================
local debugSection = debugTab:Section({ Title = "Diagnostics", Icon = "bug", Box = true, BoxBorder = true, Opened = true })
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
            incomeLabel:SetTitle(string.format("Bank rate: %s/s | base value: %s | factor: %s",
                formatShort(incomeCache.rate), formatShort(incomeCache.sum),
                incomeCache.factor and string.format("%.6f", incomeCache.factor) or "--"))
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
}
