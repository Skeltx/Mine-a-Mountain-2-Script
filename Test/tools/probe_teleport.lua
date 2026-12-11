-- MaM2 teleport probe: how far can we move before the server pulls us back?
-- Standalone. Does not load MaM2. Writes MaM2_probe.txt and prints to console.

local Players = game:GetService("Players")
local lp = Players.LocalPlayer

local lines = {}
local function log(fmt, ...)
    local s = string.format(fmt, ...)
    lines[#lines + 1] = s
    print("[probe] " .. s)
end

local c = lp.Character or lp.CharacterAdded:Wait()
local hrp = c:WaitForChild("HumanoidRootPart")
local hum = c:WaitForChild("Humanoid")

local function alive()
    return c.Parent ~= nil and hum.Health > 0 and hrp.Parent ~= nil
end

local function dist(a, b)
    return (a - b).Magnitude
end

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude or Enum.RaycastFilterType.Blacklist
params.FilterDescendantsInstances = { c }

local function floorAt(x, z)
    local hit = workspace:Raycast(Vector3.new(x, 3000, z), Vector3.new(0, -6000, 0), params)
    return hit and hit.Position or nil
end

local function put(pos)
    hrp.CFrame = CFrame.new(pos)
    hrp.AssemblyLinearVelocity = Vector3.zero
end

-- Town station exit from workspace.Gondola Layout: [50.2, 10.1, 1473.2]
local anchor = floorAt(50.2, 1473.2) or Vector3.new(50.2, 12, 1473.2)

local function reset()
    put(anchor + Vector3.new(0, 4, 0))
    task.wait(1.1)
end

-- One teleport, then watch for 1.5 s: did the server move us back?
local function probe(label, target, watch)
    if not alive() then return end
    local start = hrp.Position
    local expected = dist(target, start)
    put(target)
    local t0 = os.clock()
    local maxD, tMax = 0, -1
    local samples = {}
    while os.clock() - t0 < (watch or 1.5) do
        task.wait(0.05)
        if not alive() then break end
        local p = hrp.Position
        local d = dist(p, start)
        samples[#samples + 1] = string.format("%.1f", d)
        if d > maxD then maxD, tMax = d, os.clock() - t0 end
    end
    if not alive() then
        log("%-26s DIED", label)
        return
    end
    local final = dist(hrp.Position, start)
    local reverted = maxD > 12 and final < 10
    log("%-26s want=%4.0f max=%4.0f@%.2fs final=%4.0f revert=%s",
        label, expected, maxD, tMax, final, tostring(reverted))
    if reverted then
        log("   samples: %s", table.concat(samples, " "))
    end
end

-- Smooth push: move `speed` studs/s for `secs`, check how much survives.
local function smooth(label, speed, secs)
    if not alive() then return end
    reset()
    local start = hrp.Position
    local target = start + Vector3.new(speed * secs, 0, 0)
    local t0 = os.clock()
    local maxD = 0
    while os.clock() - t0 < secs do
        local dt = task.wait()
        if not alive() then break end
        local cur = hrp.Position
        local dir = (target - cur)
        if dir.Magnitude > 0.5 then
            put(cur + dir.Unit * math.min(dir.Magnitude, speed * dt))
        end
        maxD = math.max(maxD, dist(hrp.Position, start))
    end
    task.wait(0.6)
    if not alive() then
        log("%-26s DIED", label)
        return
    end
    log("%-26s speed=%3.0f max=%4.0f final=%4.0f (want %4.0f)",
        label, speed, maxD, dist(hrp.Position, start), speed * secs)
end

-- WalkSpeed test: does the server accept fast physics movement?
local function walkSpeedTest(speed, secs)
    if not alive() then return end
    reset()
    local start = hrp.Position
    local old = hum.WalkSpeed
    hum.WalkSpeed = speed
    hum:MoveTo(start + Vector3.new(0, 0, speed * secs))
    task.wait(secs)
    hum:MoveTo(hrp.Position)
    hum.WalkSpeed = old
    task.wait(0.4)
    if alive() then
        log("%-26s WalkSpeed=%3.0f moved=%4.0f", "walkspeed", speed, dist(hrp.Position, start))
    end
end

log("anchor=(%.1f, %.1f, %.1f) hrp=(%.1f, %.1f, %.1f)",
    anchor.X, anchor.Y, anchor.Z, hrp.Position.X, hrp.Position.Y, hrp.Position.Z)

reset()

-- 1. Single jumps to ground.
for _, d in ipairs({ 10, 25, 50, 100, 200, 400 }) do
    for _, dir in ipairs({ Vector3.new(1, 0, 0), Vector3.new(0, 0, 1) }) do
        local p = anchor + dir * d
        local g = floorAt(p.X, p.Z)
        if g then
            reset()
            probe(string.format("jump %d %s", d, tostring(dir)), g + Vector3.new(0, 3, 0))
        end
    end
end

-- 2. Vertical jump (no floor projection).
reset()
probe("jump up 60", hrp.Position + Vector3.new(0, 60, 0))

-- 3. Gondola stops: exactly the case that reverts in the script.
local stops = {
    { "stop Uncommon", Vector3.new(2, 118.2, 1187.2) },
    { "stop Rare", Vector3.new(-31.2, 314.6, 990) },
}
for _, s in ipairs(stops) do
    local g = floorAt(s[2].X, s[2].Z) or s[2]
    reset()
    probe(s[1], g + Vector3.new(0, 3, 0))
end

-- 4. Smooth movement at increasing speed.
smooth("smooth 60", 60, 1.5)
smooth("smooth 120", 120, 1.5)
smooth("smooth 240", 240, 1.5)
smooth("smooth 480", 480, 1.0)

-- 5. Physics movement with boosted WalkSpeed.
walkSpeedTest(100, 1.5)
walkSpeedTest(200, 1.5)

-- 6. Client scripts, for anti-cheat hunting.
log("--- LocalScripts in PlayerScripts ---")
for _, d in ipairs(lp.PlayerScripts:GetDescendants()) do
    if d:IsA("LocalScript") or d:IsA("ModuleScript") then
        log("  %s (%s)", d:GetFullName(), d.ClassName)
    end
end

log("--- Player / Humanoid attributes ---")
for k, v in pairs(lp:GetAttributes()) do log("  player.%s = %s", k, tostring(v)) end
for k, v in pairs(hum:GetAttributes()) do log("  hum.%s = %s", k, tostring(v)) end
for k, v in pairs(hrp:GetAttributes()) do log("  hrp.%s = %s", k, tostring(v)) end

pcall(function()
    writefile("MaM2_probe.txt", table.concat(lines, "\n"))
    print("[probe] saved MaM2_probe.txt")
end)
