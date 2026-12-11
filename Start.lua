-- ============================================================
-- MaM2 — Start (loader for the latest release)
--
-- Loads the release file from the exact HEAD commit of main.
-- raw.githubusercontent.com keeps serving the previous copy for
-- minutes after a push, so the commit SHA is resolved through the
-- GitHub API and the file is fetched from jsDelivr by SHA.
-- Raw stays as a fallback.
-- ============================================================

local REPO = "Skeltx/Mine-a-Mountain-2-Script"
local VERSION = "v0.7"
local PATH = "MaM2%20" .. VERSION .. ".lua"

local function fetch(url)
    local ok, body = pcall(function()
        return game:HttpGet(url)
    end)
    if ok and type(body) == "string" and #body > 1000 then
        return body
    end
    return nil
end

local function resolveSha()
    local body = fetch("https://api.github.com/repos/" .. REPO .. "/commits/main")
    local sha = body and body:match('"sha"%s*:%s*"(%x+)"')
    return sha
end

local function run(url)
    local src = fetch(url)
    if not src then
        return false
    end
    local chunk = loadstring(src)
    if not chunk then
        return false
    end
    local ok, err = pcall(chunk)
    if not ok then
        error("[MaM2] release " .. VERSION .. " failed: " .. tostring(err))
    end
    return true
end

print("[MaM2] Loading release " .. VERSION .. " ...")

local sha = resolveSha()
if sha and run("https://cdn.jsdelivr.net/gh/" .. REPO .. "@" .. sha .. "/" .. PATH) then
    return
end

if run("https://raw.githubusercontent.com/" .. REPO .. "/main/" .. PATH) then
    return
end

error("[MaM2] Could not download release " .. VERSION)
