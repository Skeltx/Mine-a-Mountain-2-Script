-- ============================================================
-- MaM2 — Start_Test (loader for the test build)
--
-- Loads Test/MaM2.lua straight from the repository, so every
-- push to main is testable without rebuilding a release file.
-- The cache-buster forces GitHub to return the fresh copy.
-- ============================================================

local BASE = "https://raw.githubusercontent.com/Skeltx/Mine-a-Mountain-2-Script/main/Test/MaM2.lua"
local URL = BASE .. "?t=" .. tostring(os.time())

print("[MaM2] Loading TEST build ...")
loadstring(game:HttpGet(URL))()
