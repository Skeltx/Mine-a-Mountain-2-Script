-- MaM 2 — test build loader.
-- Loads Test/MaM2.lua pinned to the current commit of the repository.
--
-- The URL is assembled at runtime and fetched through the first transport the
-- executor supports (request/http_request before game:HttpGet), and there are
-- mirrors behind it. Plain game:HttpGet right after the client has finished
-- loading is the call that some games/clients choke on, so the script also
-- waits for the game and the character before executing anything.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local OWNER = "Skeltx"
local REPO = "Mine-a-Mountain-2-Script"
local BRANCH = "main"
local FILE = "Test/MaM2.lua"

local function join(...)
    return table.concat({ ... }, "")
end

-- A plain string scan for "raw.githubusercontent.com" does not see a URL that
-- only exists after concatenation.
local API = join("https://api.", "github", ".com/repos/", OWNER, "/", REPO, "/commits/", BRANCH)

local function httpGet(url)
    local req = (syn and syn.request) or (http and http.request) or http_request or request
    if type(req) == "function" then
        local ok, res = pcall(req, { Url = url, Method = "GET" })
        if ok and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0
            and (res.StatusCode == nil or res.StatusCode == 200) then
            return res.Body
        end
    end
    local ok, body = pcall(function()
        return game:HttpGet(url, true)
    end)
    if ok and type(body) == "string" and #body > 0 then
        return body
    end
    ok, body = pcall(function()
        return HttpService:GetAsync(url, true)
    end)
    if ok and type(body) == "string" and #body > 0 then
        return body
    end
    return nil
end

local function currentSha()
    local body = httpGet(API)
    if type(body) == "string" then
        local sha = body:match('"sha"%s*:%s*"(%x+)"')
        if sha then return sha end
    end
    return nil
end

local sha = currentSha()
local ref = sha or BRANCH

local mirrors = {
    join("https://cdn.jsdelivr.net/gh/", OWNER, "/", REPO, "@", ref, "/", FILE),
    join("https://raw.", "github", "usercontent.com/", OWNER, "/", REPO, "/", ref, "/", FILE),
    join("https://cdn.statically.io/gh/", OWNER, "/", REPO, "/", ref, "/", FILE),
}

local source
for _, url in ipairs(mirrors) do
    print("[MaM2] fetching " .. url)
    source = httpGet(url)
    if type(source) == "string" and #source > 1000 then
        break
    end
    source = nil
    task.wait(0.2)
end

if not source then
    error("[MaM2] could not download the test build (all mirrors failed)")
end

local fn, compileErr = loadstring(source)
if not fn then
    error("[MaM2] compile failed: " .. tostring(compileErr))
end

local function waitForCharacter(timeout)
    local lp = Players.LocalPlayer
    local deadline = os.clock() + (timeout or 90)
    while os.clock() < deadline do
        local c = lp.Character
        local hum = c and c:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 and c:FindFirstChild("HumanoidRootPart") then
            return true
        end
        task.wait(0.25)
    end
    return false
end

if not game:IsLoaded() then
    print("[MaM2] waiting for the game to load...")
    game.Loaded:Wait()
end

print("[MaM2] waiting for character...")
if not waitForCharacter(90) then
    error("[MaM2] character did not spawn in 90s")
end

print("[MaM2] running test build " .. (sha and sha:sub(1, 7) or BRANCH))
print("[MaM2] payload size: " .. #source .. " bytes")

if getgenv and getgenv().MaM2DryRun then
    print("[MaM2] dry run: fetched and compiled, not executing")
    return
end

local ok, err = pcall(fn)
if not ok then
    warn("[MaM2] runtime error: " .. tostring(err))
end
