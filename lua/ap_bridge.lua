-- FBNeo-AP: load this script in FBNeo (or start it with launch_fightcade.bat).
-- Picks the profile for the running game and runs the Archipelago bridge.
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local ok, profile = pcall(dofile, dir .. "profiles\\" .. rom .. ".lua")

if not ok then
  gui.register(function() gui.text(4, 4, "FBNeo-AP: no profile for '" .. tostring(rom) .. "'", 0xFF6060FF) end)
  return
end

local bridge = dofile(dir .. "ap\\bridge.lua")
bridge.init(profile, bridge.default_datadir(rom))

emu.registerbefore(function() bridge.before() end)
emu.registerafter(function() bridge.after() end)
gui.register(function() bridge.draw() end)
