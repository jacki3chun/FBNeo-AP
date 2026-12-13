-- Dev test, any game with a profile: traps and gift boosts through the bridge (effects.txt).
-- In a fight, one effect at a time: hit, heal, charge, drain, jam, reverse. Checks the result of each, and
-- how joypad.get behaves while the bridge forces inputs (Reversed Controls relies on it).
-- Log: tools/test_out/effects_<rom>.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local prof = dofile(dir .. "..\\lua\\profiles\\" .. rom .. ".lua")
local bridge = dofile(dir .. "..\\lua\\ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw = memory.readbyte, memory.readword

local out = dir .. "test_out\\"
os.execute('mkdir "' .. out .. '" 2>nul')
local data = out .. "effects_" .. rom .. "_" .. os.date("%H%M%S") .. "\\"
os.execute('mkdir "' .. data .. '" 2>nul')
local logf = assert(io.open(out .. "effects_" .. rom .. ".txt", "w"))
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
local probe = nil -- when set, joypad.get() at the start of each frame is recorded here
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(30) end
local function on_select()
  if prof.on_select then return prof.on_select() end
  return rb(A.select_flag) == 0x02
end
local function life() return rw(B[1] + A.life) end
local function meter()
  if rom == "vsav" then return rb(0xFF8509) * 0x90 + rw(0xFF850A) end -- stocks and meter
  return bridge.state().meter
end
local results = {}
local function check(name, ok) results[#results + 1] = ok; log((ok and "PASS " or "FAIL ") .. name) end

local queued = ""
local n = 0
-- Queue one effect and wait until the bridge has applied it
local function apply(kind)
  n = n + 1
  local id = "e" .. n
  queued = queued .. id .. "|" .. kind .. "|Tester\n"
  write("effects.txt", queued)
  for _ = 1, 600 do
    if read("effects_done.txt"):find(id .. "\n", 1, true) then return true end
    coroutine.yield()
  end
  return false
end

local function script()
  for i = 1, 6 do wait(900 + (i - 1) * 40 - frame); tap("P1 Coin") end
  wait(1250 - frame); tap("P1 Start")
  for _ = 1, 600 do if on_select() then break end; coroutine.yield() end
  wait(60); tap(prof.buttons[1].input:format(1))
  for _ = 1, 3000 do if bridge.in_match() and life() >= prof.full_life then break end; coroutine.yield() end
  wait(120)
  log(string.format("in fight %d, P1 life %d, meter %s", rb(A.fight_index) + 1, life(), tostring(meter())))

  local before = life()
  local ok = apply("hit")
  check(string.format("hit: life %d -> %d (expect at most %d)", before, life(), before - math.floor(prof.full_life / 10)),
    ok and life() <= before - math.floor(prof.full_life / 10))

  -- heal waits until P1 has lost 30%, so hurt P1 first
  memory.writeword(B[1] + A.life, math.floor(prof.full_life / 2))
  if prof.life_backup then memory.writeword(B[1] + A.life + prof.life_backup, math.floor(prof.full_life / 2)) end
  before = life()
  ok = apply("heal")
  check(string.format("heal: life %d -> %d", before, life()), ok and life() > before)

  before = meter()
  ok = apply("charge")
  wait(2)
  check(string.format("charge: meter %s -> %s", tostring(before), tostring(meter())), ok and meter() > before)

  ok = apply("drain")
  wait(1)
  check(string.format("drain: meter now %s", tostring(meter())), ok and meter() == 0)

  ok = apply("jam")
  local jam = bridge.state().jam
  want = {[jam or ""] = true}; wait(3)
  local pad = joypad.get()
  want = {}
  check(string.format("jam: %s held by the test, reads %s", tostring(jam), tostring(pad[jam or ""])),
    ok and jam ~= nil and not pad[jam])

  -- Probe: force Up for 1 frame, then nothing. If the next frames still read Up at their start, joypad.get
  -- returns what a script forced, and swapping real held keys would feed back on itself.
  probe = {}
  want = {["P1 Up"] = true}; coroutine.yield(); want = {}
  wait(4)
  log("  probe: P1 Up read at frame start (forced only in the first): " .. table.concat(probe, " "))
  probe = nil

  ok = apply("reverse")
  -- Hold Right for 60 frames: the game must see Left (steady, every frame), never Right
  local lefts, rights, flips, last = 0, 0, 0, nil
  want = {["P1 Right"] = true}
  for _ = 1, 60 do
    coroutine.yield()
    local p = joypad.get()
    if p["P1 Left"] then lefts = lefts + 1 end
    if p["P1 Right"] then rights = rights + 1 end
    if last ~= nil and last ~= (p["P1 Left"] and true or false) then flips = flips + 1 end
    last = p["P1 Left"] and true or false
  end
  want = {}
  log(string.format("  reverse: holding Right for 60 frames read Left %d, Right %d, changes %d", lefts, rights, flips))
  check("reverse: Right held reads as Left every frame", ok and lefts >= 58 and rights == 0 and flips <= 1)
  -- After the 15 s, inputs are normal again
  wait(15 * 60)
  want = {["P1 Right"] = true}; wait(3)
  pad = joypad.get(); want = {}
  check("reverse wears off after 15 s", not bridge.state().reverse and pad["P1 Right"] and not pad["P1 Left"])

  local all = true
  for _, r in ipairs(results) do all = all and r end
  log(all and "ALL PASS" or "SOME FAILED")
  log("DONE")
end
local co = coroutine.create(script)
emu.registerbefore(function()
  if probe then probe[#probe + 1] = joypad.get()["P1 Up"] and 1 or 0 end
  bridge.before(want)
end)
emu.registerafter(function()
  frame = frame + 1
  bridge.after()
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
end)
gui.register(function() bridge.draw() end)
