-- ============================================================
-- MaM2 — Start_Test (loader for the test build)
--
-- Loads Test/MaM2.lua straight from the repository, so every
-- push to main is testable without rebuilding a release file.
-- No query string: the raw CDN caches per full URL, so a unique
-- ?t= would serve stale copies for a while.
-- ============================================================

local URL = "https://raw.githubusercontent.com/Skeltx/Mine-a-Mountain-2-Script/main/Test/MaM2.lua"

print("[MaM2] Loading TEST build ...")
loadstring(game:HttpGet(URL))()
