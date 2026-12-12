-- Dev tool for Street Fighter Alpha 2 (sfa2): checks the last unknowns for the profile.
--  1. attract demo fight: snapshot it (human flag = P1 block bytes that differ from real play)
--  2. select screen: hold the candidate select-timer word, see whether the game still auto-picks
--  3. fight as Ryu: full meter + super motion -> super fires (meter drops, P2 loses health)
--  4. meter capped at 47 + super motion -> no super
-- Log + snapshots: tools/ramscan/out/sfa2_probe_<time>/
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local outdir = dir .. "out\\sfa2_probe_" .. os.date("%Y%m%d_%H%M%S") .. "\\"
os.execute('mkdir "' .. outdir .. '" 2>nul')
local logf = assert(io.open(outdir .. "log.txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local STATE, TIMER = 0xFF8005, 0xFF8109
local P1, P2 = 0xFF8400, 0xFF8800
local SELECT_WORD = 0xFF80B2
local METER = 0xFF849E -- word, 0..144

local n = 0
local function snapshot(label)
  n = n + 1
  local f = assert(io.open(outdir .. string.format("snap_%03d_%s.bin", n, label), "wb"))
  for base = 0, 0xFFFF, 0x1000 do
    local t = memory.readbyterange(0xFF0000 + base, 0x1000)
    for i = 1, #t, 1024 do f:write(string.char(unpack(t, i, math.min(i + 1023, #t)))) end
  end
  f:close(); log("  -> snapshot " .. label)
end

local want = {}
local hold_word = nil   -- {addr, value}
local meter_set = nil   -- value written to the meter each frame
local meter_cap = nil   -- meter capped at this each frame
emu.registerbefore(function() joypad.set(want) end)
local function wait(k) for _ = 1, k do coroutine.yield() end end
local function press(keys, k)
  want = {}; for _, key in ipairs(keys) do want["P1 " .. key] = true end; wait(k); want = {}
end
local function tap(key) press({(key:gsub("^P1 ", ""))}, 6); wait(6) end
local function wait_until(cond, limit)
  for _ = 1, limit do if cond() then return true end; coroutine.yield() end
  return false
end
local function life(base) local v = rw(base + 0x50); return v >= 0x8000 and v - 0x10000 or v end

-- Shinkuu Hadoken facing right: QCF, QCF + punch
local function super_motion()
  for _ = 1, 2 do press({"Down"}, 3); press({"Down", "Right"}, 3); press({"Right"}, 3) end
  press({"Right", "Strong Punch"}, 4)
end

local function script()
  -- 1. attract demo fight: the round timer ticks (the state byte reads 00 there, not 04)
  local last, demo = rb(TIMER), false
  for _ = 1, 9000 do
    coroutine.yield()
    local t = rb(TIMER)
    if t ~= last and t > 0 and t < 0x60 then demo = true; break end
    last = t
  end
  log(string.format("demo fight seen: %s (state %02X timer %d)", tostring(demo), rb(STATE), rb(TIMER)))
  if demo then wait(60); snapshot("demo"); wait(60); snapshot("demo2") end
  -- 2. coins + Start (same timing as scan.lua), then the select screen with the timer held
  for _ = 1, 6 do press({"Coin"}, 6); wait(34) end
  wait(60); tap("P1 Start"); wait(200)
  snapshot("select_start")
  log(string.format("select: char %02X, word %04X; holding %06X at 300 for 45 s",
    rb(P1 + 0x82), rw(SELECT_WORD), SELECT_WORD))
  hold_word = {SELECT_WORD, 300}
  for s = 1, 45 do
    wait(60)
    if s % 5 == 0 then log(string.format("  hold s%d state=%02X", s, rb(STATE))) end
  end
  local held = rb(STATE) == 0x02
  hold_word = nil
  log("hold released; still on select: " .. tostring(held))
  snapshot("select")
  -- 3. pick Ryu (cursor starts on him) and fight
  if held then tap("Weak Punch") end
  last = rb(TIMER)
  wait_until(function() local t = rb(TIMER); local tick = t ~= last and t > 0 and t < 0x63; last = t; return tick end, 4000)
  wait(60)
  log(string.format("fight: P1 char %02X, life %d/%d", rb(P1 + 0x82), life(P1), life(P2)))
  snapshot("fight")
  -- walk in close
  press({"Right"}, 50); wait(10)
  meter_set = 144; wait(5); meter_set = nil
  local l2 = life(P2)
  log(string.format("full meter %d, P2 life %d: doing super", rw(METER), l2))
  super_motion(); wait(150)
  log(string.format("  after: meter %d, P2 life %d", rw(METER), life(P2)))
  -- 4. cap at 47 and try again
  wait(120)
  meter_cap = 47; meter_set = 47; wait(5); meter_set = nil
  press({"Right"}, 30); wait(10)
  l2 = life(P2)
  log(string.format("capped meter %d, P2 life %d: doing super", rw(METER), l2))
  super_motion(); wait(150)
  log(string.format("  after: meter %d, P2 life %d", rw(METER), life(P2)))
  meter_cap = nil
  log("DONE")
end

local co = coroutine.create(script)
emu.registerafter(function()
  frame = frame + 1
  if hold_word then ww(hold_word[1], hold_word[2]) end
  if meter_set then ww(METER, meter_set) end
  if meter_cap and rw(METER) > meter_cap then ww(METER, meter_cap) end
  -- keep P2 alive and P1 safe so the round lasts through both tests
  if frame > 0 and rb(STATE) == 0x04 and not hold_word then
    if life(P1) > 0 then ww(P1 + 0x50, 144); ww(P1 + 0x52, 144) end
  end
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
end)
gui.register(function()
  gui.text(4, 4, string.format("probe f%d state=%02X t=%d meter=%d life %d/%d", frame, rb(STATE),
    rb(TIMER), rw(METER), life(P1), life(P2)))
end)
