-- Dev test, any game with a profile: filler rewards through the bridge (effects.txt).
-- Boosts wait until they help: with P1 at full life and the CPU at 0 meter, Health Boost and CPU Meter Drain
-- stay queued while a CPU Hit queued after them goes through. Then each one is made useful and must apply:
-- heal (+30%), cpu_drain (CPU meter 0), charge (P1 meter up). Log: tools/test_out/rewards_<rom>.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local prof = dofile(dir .. "..\\lua\\profiles\\" .. rom .. ".lua")
local bridge = dofile(dir .. "..\\lua\\ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local out = dir .. "test_out\\"
os.execute('mkdir "' .. out .. '" 2>nul')
local data = out .. "rewards_" .. rom .. "_" .. os.date("%H%M%S") .. "\\"
os.execute('mkdir "' .. data .. '" 2>nul')
local logf = assert(io.open(out .. "rewards_" .. rom .. ".txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("%s f%d %s\n", os.date("%H:%M:%S"), frame, s)); logf:flush() end
local function read(name)
  local f = io.open(data .. name, "r"); if not f then return "" end
  local s = f:read("*a"); f:close(); return s
end
local function write(name, s) local f = assert(io.open(data .. name, "w")); f:write(s); f:close() end
write("session.txt", "protocol=1\nseed=TEST\nslot=1\nlock_buttons=0\nlock_characters=0\nlock_super=0\n" ..
  "buttons=\ncharacters=\nsuper=1\n")
bridge.init(prof, data)

-- Meter of player n, as one number (Vampire Savior: stocks * 0x90 + meter)
local function meter(n)
  local p = B[n]
  if rom == "vsav" then return rb(p + 0x109) * 0x90 + rw(p + 0x10A) end
  if prof.meter_word then return rw(p + A.meter) end
  return rb(p + A.meter)
end
local function set_meter(n, v)
  local p = B[n]
  if rom == "vsav" then wb(p + 0x109, math.floor(v / 0x90)); ww(p + 0x10A, v % 0x90); return end
  if prof.meter_word then ww(p + A.meter, v) else wb(p + A.meter, v) end
end
local function life(n) return rw(B[n] + A.life) end
local function set_life(n, v) ww(B[n] + A.life, v); if prof.life_backup then ww(B[n] + A.life + prof.life_backup, v) end end

local want = {}
local hold = nil -- while set, called every frame before the bridge runs (keeps P1 full, CPU meter empty)
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(30) end
local function on_select()
  if prof.on_select then return prof.on_select() end
  return rb(A.select_flag) == 0x02
end
local results = {}
local function check(name, ok) results[#results + 1] = ok; log((ok and "PASS " or "FAIL ") .. name) end

local queued = ""
local function queue(id, kind) queued = queued .. id .. "|" .. kind .. "|Tester\n"; write("effects.txt", queued) end
local function done(id) return read("effects_done.txt"):find(id .. "\n", 1, true) ~= nil end
local function until_done(id, n)
  for _ = 1, n or 600 do if done(id) then return true end; coroutine.yield() end
  return false
end

local function script()
  for i = 1, 6 do wait(900 + (i - 1) * 40 - frame); tap("P1 Coin") end
  wait(1250 - frame); tap("P1 Start")
  for _ = 1, 600 do if on_select() then break end; coroutine.yield() end
  wait(60); tap(prof.buttons[1].input:format(1))
  for _ = 1, 3000 do if bridge.in_match() and life(1) >= prof.full_life then break end; coroutine.yield() end
  wait(120)
  local full = prof.full_life
  log(string.format("in fight %d, P1 life %d, CPU life %d, P1 meter %d, CPU meter %d", rb(A.fight_index) + 1,
    life(1), life(2), meter(1), meter(2)))

  -- 1. Not useful yet: heal (P1 full) and cpu_drain (CPU empty) wait; cpu_hit, queued last, goes through
  hold = function() set_life(1, full); set_meter(2, 0) end
  wait(2)
  local cpu = life(2)
  queue("r1", "heal"); queue("r2", "cpu_drain"); queue("r3", "cpu_hit")
  local hit = until_done("r3")
  local expect = math.max(1, cpu - math.floor(full * 15 / 100))
  check(string.format("cpu_hit applied past waiting boosts: CPU life %d -> %d (expect %d)", cpu, life(2), expect),
    hit and life(2) == expect)
  wait(200)
  check(string.format("heal and cpu_drain wait while useless (pending: %s)", bridge.state().pending_kinds),
    not done("r1") and not done("r2"))
  hold = nil

  -- 2. P1 hurt: heal applies
  local hurt = math.floor(full / 2)
  set_life(1, hurt)
  local ok = until_done("r1")
  check(string.format("heal once hurt: life %d -> %d (expect %d)", hurt, life(1), hurt + math.floor(full * 3 / 10)),
    ok and life(1) == hurt + math.floor(full * 3 / 10))

  -- 3. CPU has meter: cpu_drain applies
  set_meter(2, 0x90 + 0x20)
  ok = until_done("r2")
  wait(1)
  check(string.format("cpu_drain once the CPU has meter: CPU meter now %d", meter(2)), ok and meter(2) == 0)

  -- 4. charge: P1 meter goes up
  set_meter(1, 0)
  wait(1)
  queue("r4", "charge")
  ok = until_done("r4")
  wait(1)
  check(string.format("charge: P1 meter 0 -> %d", meter(1)), ok and meter(1) > 0)

  local all = true
  for _, r in ipairs(results) do all = all and r end
  log(all and "ALL PASS" or "SOME FAILED")
  log("DONE")
end
local co = coroutine.create(script)
emu.registerbefore(function() bridge.before(want) end)
emu.registerafter(function()
  frame = frame + 1
  if hold then hold() end
  bridge.after()
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
end)
gui.register(function() bridge.draw() end)
