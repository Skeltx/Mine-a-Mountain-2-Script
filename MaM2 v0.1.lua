--[[
    Mine a Mountain 2 — script by Skeltx
    v0.1 (dev)
    Функции: ESP кристаллов, авто-добыча, авто-продажа, отладочная вкладка.
]]

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local vim = game:GetService("VirtualInputManager")

local lp = Players.LocalPlayer
local remotes = RS:WaitForChild("Remotes")
local crystalsFolder = workspace:WaitForChild("Crystals")

local WINDUI_URL = "https://raw.githubusercontent.com/Skeltx/Mine-a-Mountain-2-Script/main/lib/WindUI.lua"
local okWind, WindUI = pcall(function()
    return loadstring(game:HttpGet(WINDUI_URL))()
end)
if not okWind or type(WindUI) ~= "table" then
    error("[MaM2] WindUI load failed: " .. tostring(WindUI))
end

-- ============================================================
-- Конфиг
-- ============================================================
local CONFIG_PATH = "MaM2/config.json"
local cfg = {
    espEnabled = true,
    espNames = true,
    espValues = true,
    espHighlight = false,
    espMaxDist = 400,
    espRareOnly = false,

    workerEnabled = false,
    workerMaxDist = 2000,
    autoSell = true,
    minRarity = "Common",

    menuKey = "RightControl",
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
-- Данные кристаллов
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

local function num(v) return tonumber(v) or 0 end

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
        expire = num(c:GetAttribute("ExpireAt")),
        perKg = weight > 0 and (value / weight) or 0,
    }
end

local function accessible(c)
    local i = info(c)
    if not i then return nil end
    if i.broken or i.embedded or i.value <= 0 then return nil end
    return i
end

local function allCrystals()
    local list = {}
    for _, c in ipairs(crystalsFolder:GetChildren()) do
        local i = info(c)
        if i then list[#list + 1] = i end
    end
    return list
end

local function hrp()
    local ch = lp.Character
    return ch and ch:FindFirstChild("HumanoidRootPart")
end

local function distanceTo(pos)
    local h = hrp()
    return h and (pos - h.Position).Magnitude or math.huge
end

local function teleport(pos)
    local h = hrp()
    if not h then return false end
    pcall(function() h.CFrame = CFrame.new(pos) end)
    task.wait(0.45)
    local h2 = hrp()
    return h2 and (h2.Position - pos).Magnitude < 12 or false
end

local function rarityAtLeast(rarity, min)
    return (RARITY_RANK[rarity] or 1) >= (RARITY_RANK[min] or 1)
end

-- ============================================================
-- Статистика / события сервера
-- ============================================================
local stats = {
    collected = 0,
    coinsStart = num(lp:GetAttribute("Coins")),
    lastCollect = nil,
    backpackFull = false,
    running = false,
    status = "idle",
}

local collectSignal = 0
for _, d in ipairs(remotes:GetDescendants()) do
    if d:IsA("RemoteEvent") or d.ClassName == "UnreliableRemoteEvent" then
        local name = d.Name
        if name == "CrystalCollected" then
            pcall(function()
                d.OnClientEvent:Connect(function(t)
                    collectSignal = collectSignal + 1
                    stats.collected = stats.collected + 1
                    if type(t) == "table" then
                        stats.lastCollect = { name = t.name, rarity = t.rarity, kg = t.kg, value = t.value }
                    end
                end)
            end)
        elseif name == "BackpackFull" then
            pcall(function()
                d.OnClientEvent:Connect(function()
                    stats.backpackFull = true
                end)
            end)
        end
    end
end

-- ============================================================
-- WindUI
-- ============================================================
-- Повторный инжект: убираем старое окно, чтобы не плодить копии.
local previous = getgenv().MaM2
if previous and previous.window then
    pcall(function() previous.window:Destroy() end)
end

local Window = WindUI:CreateWindow({
    Title = "Mine a Mountain 2",
    Author = "by Skeltx",
    Folder = "Skeltx",
    Icon = "pickaxe",
    Theme = "Dark",
    Size = UDim2.fromOffset(640, 460),
    Transparent = true,
    Resizable = true,
    HideSearchBar = false,
    ToggleKey = Enum.KeyCode[cfg.menuKey] or Enum.KeyCode.RightControl,
})

local espTab = Window:Tab({ Title = "ESP", Icon = "eye" })
local workerTab = Window:Tab({ Title = "Worker", Icon = "bot" })
local settingsTab = Window:Tab({ Title = "Settings", Icon = "settings" })
local debugTab = Window:Tab({ Title = "Debug", Icon = "bug" })

-- ============================================================
-- ESP
-- ============================================================
local espState = {
    billboards = {},
    highlights = {},
}

local function clearESP()
    for inst, bb in pairs(espState.billboards) do
        pcall(function() bb:Destroy() end)
    end
    for inst, hl in pairs(espState.highlights) do
        pcall(function() hl:Destroy() end)
    end
    espState.billboards = {}
    espState.highlights = {}
end

local espFolder = Instance.new("Folder")
espFolder.Name = "MaM2_ESP"
espFolder.Parent = workspace

local function makeBillboard(i)
    local bb = Instance.new("BillboardGui")
    bb.Name = "MaM2_ESP"
    bb.AlwaysOnTop = true
    bb.Size = UDim2.fromOffset(220, 46)
    bb.StudsOffset = Vector3.new(0, 2, 0)
    bb.MaxDistance = cfg.espMaxDist
    bb.Adornee = i.inst

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamBold
    label.TextScaled = false
    label.TextSize = 13
    label.TextWrapped = true
    label.TextColor3 = RARITY_COLOR[i.rarity] or Color3.new(1, 1, 1)
    label.TextStrokeTransparency = 0.4
    label.Text = ""
    label.Parent = bb
    bb.Parent = espFolder
    return bb, label
end

local function espLoop()
    task.spawn(function()
        while true do
            task.wait(0.3)
            if not cfg.espEnabled then
                clearESP()
            else
                local seen = {}
                local list = {}
                for _, c in ipairs(crystalsFolder:GetChildren()) do
                    local i = accessible(c)
                    if i and rarityAtLeast(i.rarity, cfg.espRareOnly and "Rare" or "Common") then
                        local d = distanceTo(c.Position)
                        if d <= cfg.espMaxDist then
                            i.dist = d
                            list[#list + 1] = i
                        end
                    end
                end
                table.sort(list, function(a, b) return a.dist < b.dist end)
                for idx = 1, math.min(#list, 120) do
                    local i = list[idx]
                    seen[i.inst] = true
                    local bb, label = espState.billboards[i.inst], nil
                    if bb then
                        label = bb:FindFirstChildWhichIsA("TextLabel")
                    else
                        bb, label = makeBillboard(i)
                        espState.billboards[i.inst] = bb
                    end
                    bb.MaxDistance = cfg.espMaxDist
                    local parts = {}
                    if cfg.espNames then parts[#parts + 1] = i.name end
                    parts[#parts + 1] = i.rarity
                    local line2 = {}
                    if cfg.espValues then
                        line2[#line2 + 1] = string.format("%d$", i.value)
                        line2[#line2 + 1] = string.format("%.1fкг", i.weight)
                        line2[#line2 + 1] = string.format("%d$/кг", i.perKg)
                    end
                    line2[#line2 + 1] = string.format("%dm", math.floor(i.dist))
                    if label then
                        label.Text = table.concat(parts, " | ") .. "\n" .. table.concat(line2, " ")
                        label.TextColor3 = RARITY_COLOR[i.rarity] or Color3.new(1, 1, 1)
                    end
                    if cfg.espHighlight then
                        local hl = espState.highlights[i.inst]
                        if not hl then
                            hl = Instance.new("Highlight")
                            hl.Name = "MaM2_HL"
                            hl.Adornee = i.inst
                            hl.FillColor = RARITY_COLOR[i.rarity] or Color3.new(1, 1, 1)
                            hl.FillTransparency = 0.7
                            hl.OutlineColor = Color3.new(1, 1, 1)
                            hl.OutlineTransparency = 0.5
                            hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                            hl.Parent = espFolder
                            espState.highlights[i.inst] = hl
                        end
                    end
                end
                for inst, bb in pairs(espState.billboards) do
                    if not seen[inst] then
                        pcall(function() bb:Destroy() end)
                        espState.billboards[inst] = nil
                        local hl = espState.highlights[inst]
                        if hl then pcall(function() hl:Destroy() end); espState.highlights[inst] = nil end
                    end
                end
            end
        end
    end)
end

-- ============================================================
-- Добыча и продажа
-- ============================================================
local blacklist = {}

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
                cands[#cands + 1] = i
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
    local okTp = teleport(i.inst.Position + Vector3.new(0, 3, 0))
    if not okTp then return false, "teleport" end
    task.wait(0.35)
    local hits = math.max(1, math.ceil(num(i.hp) / 25))
    local deadline = os.clock() + hits * 0.9 + 1.5
    while os.clock() < deadline do
        holdEFor(0.45)
        if collectSignal > before then return true, "ok" end
        if not i.inst.Parent then return true, "gone" end
        task.wait(0.1)
    end
    return false, "timeout"
end

local traderCache
local function findTrader()
    if traderCache and traderCache.Parent then return traderCache end
    local map = workspace:FindFirstChild("Map")
    local section = map and map:FindFirstChild("SellSection")
    local model = section and (section:FindFirstChild("Trader") or section:FindFirstChildWhichIsA("Model"))
    if model then
        traderCache = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChildWhichIsA("BasePart")
    end
    return traderCache
end

local sellFn = remotes:FindFirstChild("SellCrystals")

local function sellAll()
    if not sellFn then return false, "no remote" end
    local pos = findTrader()
    if not pos then return false, "no trader" end
    if not teleport(pos.Position + Vector3.new(0, 3, 3)) then return false, "tp seller" end
    task.wait(0.6)
    local before = num(lp:GetAttribute("SellableValue"))
    local ok, res = pcall(function() return sellFn:InvokeServer("sell") end)
    task.wait(0.8)
    local after = num(lp:GetAttribute("SellableValue"))
    stats.backpackFull = false
    return ok and (after < before or after <= 0), tostring(res)
end

local workerActive = false
local failsStreak = 0

local function workerLoop()
    task.spawn(function()
        while true do
            task.wait(0.4)
            if not cfg.workerEnabled then
                stats.running = false
                stats.status = "выключен"
            else
                stats.running = true
                local sellable = num(lp:GetAttribute("SellableValue"))
                if cfg.autoSell and sellable > 0 and (stats.backpackFull or failsStreak >= 3) then
                    stats.status = "продажа"
                    local ok = sellAll()
                    failsStreak = 0
                    table.clear(blacklist)
                    stats.status = ok and "продано" or "продажа не удалась"
                else
                    local target = pickTarget()
                    if target then
                        stats.status = "добыча: " .. target.name
                        local ok, reason = mineTarget(target)
                        if ok then
                            stats.status = "собрано: " .. target.name
                            failsStreak = 0
                        else
                            blacklist[target.template] = os.clock()
                            failsStreak = failsStreak + 1
                            stats.status = "не вышло (" .. tostring(reason) .. "): " .. target.name
                        end
                    else
                        stats.status = "нет доступных кристаллов"
                        task.wait(1)
                    end
                end
            end
        end
    end)
end

-- ============================================================
-- UI: ESP
-- ============================================================
local espSection = espTab:Section({ Title = "Кристаллы", Icon = "gem", Box = true, BoxBorder = true, Opened = true })
espSection:Toggle({
    Title = "ESP включён",
    Value = cfg.espEnabled,
    Flag = "espEnabled",
    Callback = function(v) cfg.espEnabled = v; saveConfig() end,
})
espSection:Toggle({
    Title = "Имена",
    Value = cfg.espNames,
    Flag = "espNames",
    Callback = function(v) cfg.espNames = v; saveConfig() end,
})
espSection:Toggle({
    Title = "Цена / вес",
    Value = cfg.espValues,
    Flag = "espValues",
    Callback = function(v) cfg.espValues = v; saveConfig() end,
})
espSection:Toggle({
    Title = "Подсветка (Highlight)",
    Value = cfg.espHighlight,
    Flag = "espHighlight",
    Callback = function(v) cfg.espHighlight = v; saveConfig() end,
})
espSection:Toggle({
    Title = "Только Rare+",
    Value = cfg.espRareOnly,
    Flag = "espRareOnly",
    Callback = function(v) cfg.espRareOnly = v; saveConfig() end,
})
espSection:Slider({
    Title = "Дистанция ESP",
    Value = { Min = 50, Max = 3000, Default = cfg.espMaxDist },
    Step = 10,
    Flag = "espMaxDist",
    Callback = function(v) cfg.espMaxDist = v; saveConfig() end,
})

-- ============================================================
-- UI: Worker
-- ============================================================
local workerSection = workerTab:Section({ Title = "Авто-добыча", Icon = "bot", Box = true, BoxBorder = true, Opened = true })
workerSection:Toggle({
    Title = "Воркер включён",
    Value = cfg.workerEnabled,
    Flag = "workerEnabled",
    Callback = function(v) cfg.workerEnabled = v; saveConfig() end,
})
workerSection:Toggle({
    Title = "Авто-продажа",
    Value = cfg.autoSell,
    Flag = "autoSell",
    Callback = function(v) cfg.autoSell = v; saveConfig() end,
})
workerSection:Dropdown({
    Title = "Минимальная редкость",
    Values = RARITIES,
    Value = cfg.minRarity,
    Flag = "minRarity",
    Callback = function(v) cfg.minRarity = v; saveConfig() end,
})
workerSection:Slider({
    Title = "Радиус поиска",
    Value = { Min = 100, Max = 8000, Default = cfg.workerMaxDist },
    Step = 50,
    Flag = "workerMaxDist",
    Callback = function(v) cfg.workerMaxDist = v; saveConfig() end,
})

local statusLabel = workerSection:Paragraph({ Title = "Статус: idle" })
workerSection:Button({
    Title = "Продать сейчас",
    Callback = function()
        local ok, res = sellAll()
        statusLabel:SetTitle("Продажа: " .. tostring(ok) .. " " .. tostring(res))
    end,
})

-- ============================================================
-- UI: Settings
-- ============================================================
local setSection = settingsTab:Section({ Title = "Общее", Icon = "settings", Box = true, BoxBorder = true, Opened = true })
setSection:Button({
    Title = "Сбросить конфиг",
    Callback = function()
        pcall(function() if delfile and isfile(CONFIG_PATH) then delfile(CONFIG_PATH) end end)
    end,
})
setSection:Paragraph({ Title = "Конфиг: " .. CONFIG_PATH })

-- ============================================================
-- UI: Debug
-- ============================================================
local debugSection = debugTab:Section({ Title = "Диагностика", Icon = "bug", Box = true, BoxBorder = true, Opened = true })
local debugOut = debugSection:Paragraph({ Title = "…" })

local function dbg(text)
    debugOut:SetTitle(tostring(text))
end

debugSection:Button({
    Title = "Ближайший доступный",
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
            dbg(string.format("%s (%s) %d$ %.1fкг %d$/кг HP=%d/%d dist=%.0f",
                best.name, best.rarity, best.value, best.weight, best.perKg, best.hp, best.maxHp, bd))
        else
            dbg("нет доступных кристаллов")
        end
    end,
})
debugSection:Button({
    Title = "Тест E на ближайшем",
    Callback = function()
        local best, bd
        for _, c in ipairs(crystalsFolder:GetChildren()) do
            local i = accessible(c)
            if i then
                local d = distanceTo(c.Position)
                if d < (bd or math.huge) then best, bd = i, d end
            end
        end
        if not best then dbg("нет цели") return end
        local before = collectSignal
        teleport(best.inst.Position + Vector3.new(0, 3, 0))
        task.wait(0.5)
        holdEFor(1.2)
        task.wait(0.8)
        dbg("E тест: collected=" .. tostring(collectSignal > before) .. " (" .. best.name .. ")")
    end,
})
debugSection:Button({
    Title = "Дамп кристалла в файл",
    Callback = function()
        local lines = {}
        for _, c in ipairs(crystalsFolder:GetChildren()) do
            local i = info(c)
            if i then
                lines[#lines + 1] = string.format("%s | %s | %d$ | %.1fкг | %d$/кг | HP %d/%d | embedded=%s | broken=%s",
                    i.template, i.rarity, i.value, i.weight, i.perKg, i.hp, i.maxHp, tostring(i.embedded), tostring(i.broken))
            end
        end
        pcall(writefile, "MaM2_crystals.txt", table.concat(lines, "\n"))
        dbg("сохранено MaM2_crystals.txt (" .. #lines .. ")")
    end,
})
debugSection:Button({
    Title = "Продать (тест)",
    Callback = function()
        local ok, res = sellAll()
        dbg("sell ok=" .. tostring(ok) .. " " .. tostring(res))
    end,
})
debugSection:Button({
    Title = "Дамп BackpackCatalog",
    Callback = function()
        local cat = RS:FindFirstChild("BackpackCatalog")
        if not cat then dbg("BackpackCatalog не найден") return end
        local ok, data = pcall(require, cat)
        if not ok then dbg("require failed: " .. tostring(data)) return end
        local okEnc, encoded = pcall(function() return HttpService:JSONEncode(data) end)
        if okEnc then
            pcall(writefile, "MaM2_backpack.json", encoded)
            dbg("сохранено MaM2_backpack.json (" .. #encoded .. " байт)")
        else
            dbg("encode failed: " .. tostring(encoded))
        end
    end,
})
debugSection:Button({
    Title = "Статистика",
    Callback = function()
        dbg(string.format("собрано=%d монеты=%d(+%d) кг=%.1f sellable=%d статус=%s",
            stats.collected, num(lp:GetAttribute("Coins")), num(lp:GetAttribute("Coins")) - stats.coinsStart,
            num(lp:GetAttribute("CarriedKg")), num(lp:GetAttribute("SellableValue")), stats.status))
    end,
})

-- ============================================================
-- Запуск
-- ============================================================
espLoop()
workerLoop()

task.spawn(function()
    while true do
        task.wait(0.5)
        pcall(function() statusLabel:SetTitle("Статус: " .. stats.status) end)
    end
end)

getgenv().MaM2 = { window = Window, cfg = cfg, stats = stats, teleport = teleport, sellAll = sellAll }
