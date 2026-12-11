-- MaM2 teleport probe v3. Stage from getgenv().MaM2ProbeStage (default 0).
-- Stage 0 does nothing but print: if even that closes the client, the problem
-- is the loader/executor, not the teleport code.
--   1: 10 and 25 stud hops
--   2: 50 and 100 stud hops
--   3: smooth 120 / 240 studs per second
--   4: gondola stops + 200 / 400 hops
--   5: boosted WalkSpeed + client scripts dump

local STAGE = (getgenv() and getgenv().MaM2ProbeStage) or 0
local OUT = "MaM2_probe.txt"

print("[probe] file loaded, stage=" .. tostring(STAGE))

local lines = {}
local function log(fmt, ...)
    local s = string.format(fmt, ...)
    lines[#lines + 1] = s
    print("[probe] " .. s)
end

local function save()
    pcall(function()
        if writefile then writefile(OUT, table.concat(lines, "\n")) end
    end)
end

local ok, err = pcall(function()
    local Players = game:GetService("Players")
    local lp = Players.LocalPlayer
    local c = lp.Character or lp.CharacterAdded:Wait()
    local hrp = c:WaitForChild("HumanoidRootPart")
    local hum = c:WaitForChild("Humanoid")

    log("char=%s health=%.0f pos=(%.1f, %.1f, %.1f)",
        c.Name, hum.Health, hrp.Position.X, hrp.Position.Y, hrp.Position.Z)
    if STAGE == 0 then return end

    local filter = Enum.RaycastFilterType.Exclude
    if not filter then filter = Enum.RaycastFilterType.Blacklist end
    local params = RaycastParams.new()
    params.FilterType = filter
    params.FilterDescendantsInstances = { c }

    local function alive()
        return c.Parent ~= nil and hum.Health > 0 and hrp.Parent ~= nil
    end
    local function dist(a, b) return (a - b).Magnitude end
    local function groundBelow(pos)
        local hit = workspace:Raycast(Vector3.new(pos.X, pos.Y + 400, pos.Z), Vector3.new(0, -1200, 0), params)
        return hit and hit.Position or nil
    end
    local function put(pos)
        log("  put (%.1f, %.1f, %.1f)", pos.X, pos.Y, pos.Z)
        hrp.CFrame = CFrame.new(pos)
        hrp.AssemblyLinearVelocity = Vector3.zero
    end
    local function probe(label, target, watch)
        if not alive() then log("%s: character gone", label); return end
        local start = hrp.Position
        log("%s: jump want=%.0f", label, dist(target, start))
        put(target)
        local t0 = os.clock()
        local maxD, tMax = 0, -1
        while os.clock() - t0 < (watch or 1.2) do
            task.wait(0.05)
            if not alive() then break end
            local d = dist(hrp.Position, start)
            if d > maxD then maxD, tMax = d, os.clock() - t0 end
        end
        if not alive() then log("%s: DIED", label); return end
        local final = dist(hrp.Position, start)
        log("%s: max=%.0f@%.2fs final=%.0f revert=%s", label, maxD, tMax, final, tostring(maxD > 12 and final < 10))
    end
    local function hop(distance, watch)
        local start = hrp.Position
        local target = groundBelow(start + Vector3.new(distance, 0, 0)) or (start + Vector3.new(distance, 0, 0))
        probe(string.format("hop %d", distance), target + Vector3.new(0, 3, 0), watch)
        if alive() then
            put(start + Vector3.new(0, 3, 0))
            task.wait(0.8)
        end
    end
    local function smooth(speed, secs)
        log("smooth %d for %.1fs", speed, secs)
        local start = hrp.Position
        local target = start + Vector3.new(speed * secs, 0, 0)
        local t0 = os.clock()
        local maxD = 0
        while os.clock() - t0 < secs do
            local dt = task.wait()
            if not alive() then break end
            local cur = hrp.Position
            local dir = target - cur
            if dir.Magnitude > 0.5 then
                put(cur + dir.Unit * math.min(dir.Magnitude, speed * dt))
            end
            maxD = math.max(maxD, dist(hrp.Position, start))
        end
        task.wait(0.5)
        if not alive() then log("smooth %d: DIED", speed); return end
        log("smooth %d: max=%.0f final=%.0f (want %.0f)", speed, maxD, dist(hrp.Position, start), speed * secs)
        put(start + Vector3.new(0, 3, 0))
        task.wait(0.8)
    end
    local function walkTest(speed, secs)
        log("walkspeed %d for %.1fs", speed, secs)
        local start = hrp.Position
        local old = hum.WalkSpeed
        hum.WalkSpeed = speed
        hum:MoveTo(start + Vector3.new(0, 0, speed * secs))
        task.wait(secs)
        hum:MoveTo(hrp.Position)
        hum.WalkSpeed = old
        task.wait(0.3)
        if alive() then log("walkspeed %d: moved=%.0f", speed, dist(hrp.Position, start)) end
    end

    if STAGE == 1 then
        hop(10)
        hop(25)
    elseif STAGE == 2 then
        hop(50)
        hop(100)
    elseif STAGE == 3 then
        smooth(120, 1.2)
        smooth(240, 1.2)
    elseif STAGE == 4 then
        local stops = {
            { "stop Uncommon", Vector3.new(2, 118.2, 1187.2) },
            { "stop Rare", Vector3.new(-31.2, 314.6, 990) },
        }
        for _, s in ipairs(stops) do
            local g = groundBelow(s[2]) or s[2]
            probe(s[1], g + Vector3.new(0, 3, 0), 1.5)
            task.wait(0.5)
        end
        hop(200)
        hop(400)
    elseif STAGE == 5 then
        walkTest(100, 1.2)
        walkTest(200, 1.2)
        log("--- client scripts ---")
        for _, d in ipairs(lp.PlayerScripts:GetDescendants()) do
            if d:IsA("LocalScript") or d:IsA("ModuleScript") then
                log("  %s", d:GetFullName())
            end
        end
    end
end)

if not ok then log("ERROR: %s", tostring(err)) end
save()
log("done stage %s", tostring(STAGE))
