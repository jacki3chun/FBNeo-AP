-- Dev test, any game with a profile: leave the select cursor on a locked character with no input and
-- check the game does not auto-pick it (the bridge holds the select timer). The session unlocks only
-- the character id in env AP_TEST_UNLOCK (default 2), so the starting cursor must be on another one.
-- Log: tools/test_out/select_hold_<rom>.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local prof = dofile(dir .. "..\\lua\\profiles\\" .. rom .. ".lua")
local bridge = dofile(dir .. "..\\lua\\ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb = memory.readbyte

local out = dir .. "test_out\\"
os.execute('mkdir "' .. out .. '" 2>nul')
local data = out .. "hold_" .. rom .. "_" .. os.date("%H%M%S") .. "\\"
os.execute('mkdir "' .. data .. '" 2>nul')
local logf = assert(io.open(out .. "select_hold_" .. rom .. ".txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local f = assert(io.open(data .. "session.txt", "w"))
f:write("protocol=1\nseed=TEST\nslot=1\nlock_buttons=0\nlock_characters=1\nlock_super=0\n" ..
  "buttons=LP,MP,HP,LK,MK,HK\ncharacters=" .. (os.getenv("AP_TEST_UNLOCK") or "2") .. "\nsuper=1\n")
f:close()
bridge.init(prof, data)

local want = {}
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(30) end
local function on_select()
  if prof.on_select then return prof.on_select() end
  return rb(A.select_flag) == 0x02
end

local function script()
  for i = 1, 6 do wait(900 + (i - 1) * 40 - frame); tap("P1 Coin") end
  wait(1250 - frame); tap("P1 Start")
  for _ = 1, 600 do if on_select() then break end; coroutine.yield() end
  wait(60)
  local start_char = rb(B[1] + A.character)
  log(string.format("on select, cursor on %s (locked)", tostring(prof.characters[start_char])))
  for s = 1, 45 do
    wait(60)
    if s % 5 == 0 then
      log(string.format("  %2d s: on select %s, cursor %02X", s, tostring(on_select()), rb(B[1] + A.character)))
    end
  end
  log(string.format("%s still on select after 45 s on locked %s", on_select() and "PASS" or "FAIL",
    tostring(prof.characters[start_char])))
  log("DONE")
end
local co = coroutine.create(script)
emu.registerbefore(function() bridge.before(want) end)
emu.registerafter(function()
  frame = frame + 1
  bridge.after()
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
end)
gui.register(function() bridge.draw() end)
