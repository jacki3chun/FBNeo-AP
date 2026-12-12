-- Spike (plan step 1): input names, file I/O, forced button release.
-- Callback style (no blocking loop), so it can load at emulator startup.
-- Writes spike_out.txt next to this script.
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local out = assert(io.open(dir .. "spike_out.txt", "w"))
local function log(s) out:write(s, "\n"); out:flush() end

log("rom=" .. tostring(emu.romname()))

local frames = 0
local LOCKED = "P1 Coin"
local UNLOCK_AT = 1200

emu.registerbefore(function()
  frames = frames + 1
  -- Force-release one button every frame from frame 120 on.
  if frames >= 120 and frames < UNLOCK_AT then joypad.set({[LOCKED] = false}) end
end)

emu.registerafter(function()
  if frames == 60 then
    local keys = {}
    for k, v in pairs(joypad.get()) do keys[#keys + 1] = k .. "=" .. tostring(v) end
    table.sort(keys)
    log("inputs:\n  " .. table.concat(keys, "\n  "))
  elseif frames == 180 then
    log("frame180 ok, framecount=" .. tostring(emu.framecount()))
  end
end)

gui.register(function()
  gui.text(4, 4, "AP spike f" .. frames .. "  " .. LOCKED .. (frames < UNLOCK_AT and " LOCKED" or " free"))
end)
