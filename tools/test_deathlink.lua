-- Dev test, any game with a profile: DeathLink through the bridge, with no input from P1.
--  1. A death written to deaths.txt in a fight drops P1 to 1 health (and is marked in deaths_done.txt).
--  2. More deaths, until P1 loses the fight: the bridge writes a "lost" event with dl=1, so the client
--     won't send that loss back out as a new death.
-- Log: tools/test_out/deathlink_<rom>.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local prof = dofile(dir .. "..\\lua\\profiles\\" .. rom .. ".lua")
local bridge = dofile(dir .. "..\\lua\\ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw = memory.readbyte, memory.readword

local out = dir .. "test_out\\"
os.execute('mkdir "' .. out .. '" 2>nul')
local data = out .. "death_" .. rom .. "_" .. os.date("%H%M%S") .. "\\"
os.execute('mkdir "' .. data .. '" 2>nul')
local logf = assert(io.open(out .. "deathlink_" .. rom .. ".txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local function read(name)
  local f = io.open(data .. name, "r"); if not f then return "" end
  local s = f:read("*a"); f:close(); return s
end
local function write(name, s) local f = assert(io.open(data .. name, "w")); f:write(s); f:close() end
write("session.txt", "protocol=1\nseed=TEST\nslot=1\nlock_buttons=0\nlock_characters=0\nlock_super=0\n" ..
  "buttons=\ncharacters=\nsuper=1\n")
bridge.init(prof, data)

local want = {}
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(30) end
local function on_select()
  if prof.on_select then return prof.on_select() end
  return rb(A.select_flag) == 0x02
end
local function life() return rw(B[1] + A.life) end
local pass = {}
local function check(name, ok) pass[#pass + 1] = ok; log((ok and "PASS " or "FAIL ") .. name) end

local function script()
  for i = 1, 6 do wait(900 + (i - 1) * 40 - frame); tap("P1 Coin") end
  wait(1250 - frame); tap("P1 Start")
  for _ = 1, 600 do if on_select() then break end; coroutine.yield() end
  wait(60); tap(prof.buttons[1].input:format(1))
  -- into the fight: wait until P1 has full health and the fight is live
  for _ = 1, 3000 do if bridge.in_match() and life() >= prof.full_life then break end; coroutine.yield() end
  wait(120)
  log(string.format("in fight %d, P1 life %d", rb(A.fight_index) + 1, life()))

  write("deaths.txt", "d1|Tester (test)\n")
  local applied = false
  for _ = 1, 300 do
    if read("deaths_done.txt"):find("d1") then applied = true; break end
    coroutine.yield()
  end
  wait(2)
  local l = life()
  check(string.format("death applied: marked taken by the bridge, P1 life %d", l), applied and l <= 1)
  if prof.life_backup then
    local red = rw(B[1] + A.life + prof.life_backup)
    log(string.format("  red health %d", red))
  end

  -- keep dropping P1 to 1 health until the fight is lost
  local n, lost_line = 1, nil
  for t = 1, 240 * 60 do
    lost_line = read("events.txt"):match("lost[^\n]*")
    if lost_line then break end
    if t % 300 == 0 then
      log(string.format("  status: life %d/%d, wins %s/%s, state %02X, match %s", life(), rw(B[2] + A.life),
        A.round_wins and rb(B[1] + A.round_wins) or "-", A.round_wins and rb(B[2] + A.round_wins) or "-",
        rb(0xFF8005), tostring(bridge.in_match())))
    end
    if t % 240 == 0 and life() > 1 and life() < 0x8000 and bridge.in_match() then
      n = n + 1
      local text = ""
      for i = 1, n do text = text .. "d" .. i .. "|Tester (test)\n" end
      write("deaths.txt", text)
      log(string.format("death d%d sent (P1 life %d)", n, life()))
    end
    coroutine.yield()
  end
  log("event: " .. tostring(lost_line))
  check("lost event written", lost_line ~= nil)
  check("lost event marked dl=1 (no bounce)", lost_line ~= nil and lost_line:find("dl=1") ~= nil)
  local all = true
  for _, ok in ipairs(pass) do all = all and ok end
  log(all and "ALL PASS" or "SOME FAILED")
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
