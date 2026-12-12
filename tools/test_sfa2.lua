-- Dev test: drive Street Fighter Alpha 2 through the AP bridge with a fake client session.
-- Checks the character lock (incl. the select auto-pick), a live unlock, the meter cap and the
-- round/fight/clear events. Skips to the last fight by writing the fight index.
-- Data folder: tools/test_out/sfa2_<time>/. Log: tools/test_out/sfa2.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local root = dir .. "..\\lua\\"
local prof = dofile(root .. "profiles\\sfa2.lua")
local bridge = dofile(root .. "ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local out = dir .. "test_out\\"
os.execute('mkdir "' .. out .. '" 2>nul')
local data = out .. "sfa2_" .. os.date("%H%M%S") .. "\\"
os.execute('mkdir "' .. data .. '" 2>nul')
local logf = assert(io.open(out .. "sfa2.txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local function write(name, text) local f = assert(io.open(data .. name, "w")); f:write(text); f:close() end

local function session(chars)
  write("session.txt", "protocol=1\nseed=TEST\nslot=1\nlock_buttons=1\nlock_characters=1\nlock_super=1\n" ..
    "buttons=MP\ncharacters=" .. chars .. "\nsuper=0\n")
end
session("13") -- Sakura only; the cursor starts on Ryu
bridge.init(prof, data)

local STATE = 0xFF8005
local want = {}
local finishing = false
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function wait_until(fn, limit)
  for _ = 1, limit or 3600 do if fn() then return true end; coroutine.yield() end
  return false
end
local function hold(keys, n) want = {}; for _, k in ipairs(keys) do want[k] = true end; wait(n); want = {} end
local function tap(key) hold({key}, 6); wait(6) end
local function result(name, ok, detail) log(string.format("%s %s %s", ok and "PASS" or "FAIL", name, detail or "")) end
local function life(p) local v = rw(B[p] + A.life); return v >= 0x8000 and v - 0x10000 or v end
local function events()
  local f = io.open(data .. "events.txt", "r"); if not f then return "" end
  local s = f:read("*a"); f:close(); return s
end

local function script()
  for _, f in ipairs({900, 940, 980, 1020, 1060, 1100}) do wait(f - frame); tap("P1 Coin") end
  wait(1200 - frame); tap("P1 Start"); wait(200)
  log(string.format("select: state %02X char %02X", rb(STATE), rb(B[1] + A.character)))

  -- 1. locked Ryu: picking does nothing, and the auto-pick never fires
  for _ = 1, 5 do tap("P1 Weak Punch"); tap("P1 Medium Punch"); wait(30) end
  result("Ryu locked: buttons do not pick", rb(STATE) == 0x02)
  wait(40 * 60)
  result("no auto-pick after 45 s on locked Ryu", rb(STATE) == 0x02,
    string.format("select timer %02X", rb(0xFFB1B2)))

  -- 2. unlock Ryu live, pick him
  session("0,13")
  wait(60)
  wb(A.fight_index, 7) -- go straight to the last fight
  tap("P1 Medium Punch")
  local picked = wait_until(function() return rb(STATE) == 0x04 end, 1800) -- pick animation + intro
  result("Ryu unlocked: picks", picked, string.format("char %02X", rb(B[1] + A.character)))
  wb(A.fight_index, 7)

  -- 3. meter cap: fill it, the bridge should cut it back to 47
  wait_until(function() return prof.in_match() and life(1) == 144 end, 3000)
  wait(240)
  ww(B[1] + A.meter, 144); wait(3)
  result("meter capped at 47", rw(B[1] + A.meter) == 47, "meter " .. rw(B[1] + A.meter))

  -- 4. win both rounds of the last fight with MP (LP is locked)
  finishing = true
  local ATTACKS = {{"P1 Right"}, {"P1 Right", "P1 Medium Punch"}, {"P1 Down", "P1 Medium Punch"}}
  local ended = false
  for _ = 1, 400 do
    if rb(STATE) == 0x0A then ended = true; break end
    for _, keys in ipairs(ATTACKS) do hold(keys, 8); wait(8) end
  end
  finishing = false
  wait(120)
  local ev = events()
  log("events:\n" .. ev)
  result("round event", ev:find("round fight=8") ~= nil)
  result("fight 8 event", ev:find("fight n=8") ~= nil)
  result("ending reached", ended)
  result("clear event for Ryu", ev:find("clear char=0") ~= nil)
  log("DONE")
end
local co = coroutine.create(script)

emu.registerbefore(function()
  local extra = {}
  for k, v in pairs(want) do extra[k] = v end
  bridge.before(extra)
end)
emu.registerafter(function()
  frame = frame + 1
  if finishing and prof.in_match() then
    local l2 = life(2)
    if l2 > 1 then ww(B[2] + A.life, 1); ww(B[2] + A.life + 2, 1) end
    ww(B[1] + A.life, 144); ww(B[1] + A.life + 2, 144)
  end
  bridge.after()
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
end)
gui.register(function()
  bridge.draw()
  gui.text(4, 214, string.format("test f%d state=%02X mode=%02X fight=%d", frame, rb(STATE), rb(0xFF8001),
    rb(A.fight_index) + 1))
end)
