-- ============================================================
-- MaM2 — Start (loader for the latest release)
--
-- Update the links below with every release.
-- Run in Xeno: paste this file and execute
-- (or just load the file if your injector supports it).
-- ============================================================

local VERSION = "v0.4"
local URL = "https://raw.githubusercontent.com/Skeltx/Mine-a-Mountain-2-Script/main/MaM2%20v0.4.lua"

print("[MaM2] Loading latest version (" .. VERSION .. ") ...")
loadstring(game:HttpGet(URL))()
