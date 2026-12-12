-- Dev test: scripted checks for the open SSF2T profile items.
-- Env AP_TEST_MODE: "p1" (default) = meter/cap/carry/perfect/continue, "p2" = P2-side start.
-- Log: tools/test_out/<mode>.txt, RAM snapshots next to it.
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local prof = dofile(dir .. "..\\lua\\profiles\\ssf2t.lua")
local A, B = prof.addr, prof.addr.player_base
local MODE = os.getenv("AP_TEST_MODE") or "p1"
local outdir = dir .. "test_out\\"
os.execute('mkdir "' .. outdir .. '" 2>nul')
local logf = assert(io.open(outdir .. MODE .. ".txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local function snapshot(label)
  local f = assert(io.open(outdir .. MODE .. "_" .. label .. ".bin", "wb"))
  for base = 0, 0xFFFF, 0x1000 do
    local t = memory.readbyterange(0xFF0000 + base, 0x1000)
    for i = 1, #t, 1024 do f:write(string.char(unpack(t, i, math.min(i + 1023, #t)))) end
  end
  f:close(); log("snapshot " .. label)
end

-- Per-frame state the test coroutine controls.
local want = {}              -- inputs to hold next frame
local keep_life = nil        -- player base whose life is kept at 144
local meter_cap = nil        -- cap P1 meter at this value

emu.registerbefore(function() joypad.set(want) end)

-- Coroutine helpers (yield = one frame).
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function wait_until(fn, limit)
  for _ = 1, limit or 3600 do if fn() then return true end; coroutine.yield() end
  log("TIMEOUT waiting"); return false
end
local function hold(keys, n) want = {}; for _, k in ipairs(keys) do want[k] = true end; wait(n); want = {} end
local function tap(key) hold({key}, 6); wait(6) end

local function pl(p, s) return "P" .. p .. " " .. s end
local function in_match() return rb(A.in_match) ~= 0 and rw(A.round_phase) == 0x0A end
local function meter(p) return rb(B[p] + A.meter) end

-- Ryu super (facing right): QCF QCF + punch.
local function super_motion(p)
  local D, DF, F = {pl(p, "Down")}, {pl(p, "Down"), pl(p, "Right")}, {pl(p, "Right")}
  for _, k in ipairs({D, DF, F, D, DF}) do hold(k, 2) end
  hold({pl(p, "Right"), pl(p, "Weak Punch")}, 3)
end

local function try_super(p, label)
  local before, minm, states = meter(p), 99, {}
  super_motion(p)
  for _ = 1, 60 do
    minm = math.min(minm, meter(p)); states[rb(B[p] + 3)] = true; coroutine.yield()
  end
  local st = {}; for s in pairs(states) do st[#st + 1] = string.format("%X", s) end
  log(string.format("%s: meter before=%d min after=%d states=%s", label, before, minm, table.concat(st, ",")))
  return minm < before
end

local function force_round(winner_base, loser_base, loser_life)
  ww(loser_base + A.life, 1); ww(loser_base + A.life + 2, 1)
  if loser_life then ww(winner_base + A.life, loser_life); ww(winner_base + A.life + 2, loser_life) end
  wb(A.round_timer, 1)
end

local function start_game(p)
  wait_until(function() return frame >= 1100 end)
  tap("P1 Coin"); wait(30)
  if p == 1 then tap("P1 Coin") end -- P2 mode: one credit only, so P1 can't join
  wait(100)
  tap(pl(p, "Start"))
  wait_until(function() return rb(A.select_flag) == 2 end); wait(30)
  tap(pl(p, "Weak Punch"))
  wait_until(in_match)
  log(string.format("in match: human P1=%d P2=%d char P1=%s P2=%s fight=%d", rb(B[1] + A.human),
    rb(B[2] + A.human), prof.characters[rb(B[1] + A.character)], prof.characters[rb(B[2] + A.character)],
    rb(A.fight_index)))
end

local function test_p1()
  start_game(1)
  -- Round 1: meter, cap, perfect, carry-over.
  keep_life = B[1]
  wait(60)
  local fired = false
  for i = 1, 3 do
    wb(B[1] + A.meter, 48); wait(2)
    if try_super(1, "super with meter 48 (try " .. i .. ")") then fired = true; break end
    wait(60)
  end
  log("RESULT super fires at 48: " .. tostring(fired))
  wait(90)
  meter_cap = 47; wb(B[1] + A.meter, 47); wait(2)
  local fired_capped = false
  for i = 1, 3 do
    if try_super(1, "super with cap 47 (try " .. i .. ")") then fired_capped = true end
    wait(60)
  end
  log("RESULT super fires with cap 47: " .. tostring(fired_capped))
  meter_cap = nil
  wb(B[1] + A.meter, 30); wait(2)
  log("set P1 meter 30 before round end; reads " .. meter(1))
  force_round(B[1], B[2])
  wait_until(function() return rw(A.round_phase) == 0x0C end); wait(60)
  log(string.format("round 1 end: P1 life=%d wins=%d meter=%d", rw(B[1] + A.life), rb(B[1] + A.round_wins), meter(1)))
  snapshot("perfect")
  keep_life = nil
  wait_until(in_match)
  log("RESULT round 2 start P1 meter=" .. meter(1) .. " (was 30 at end of round 1)")
  -- Round 2: normal win with damage, for the perfect-flag comparison.
  wait(60); force_round(B[1], B[2], 100)
  wait_until(function() return rw(A.round_phase) == 0x0C end); wait(60)
  log(string.format("round 2 end: P1 life=%d wins=%d", rw(B[1] + A.life), rb(B[1] + A.round_wins)))
  snapshot("normal")
  -- Fight 2: lose, continue.
  wait_until(in_match, 5000)
  log("fight 2 start, fight_index=" .. rb(A.fight_index))
  for r = 1, 2 do
    wait(60); force_round(B[2], B[1])
    wait_until(function() return rw(A.round_phase) == 0x0C end)
    if r == 1 then wait_until(in_match) end
  end
  wait_until(function() return rb(B[1] + A.human) == 0 end)
  log("lost fight 2, human=0, fight_index=" .. rb(A.fight_index))
  -- The continue countdown appears ~700 frames after the loss: keep pressing Start (with a coin).
  local reached = false
  for i = 1, 40 do
    if i % 5 == 1 then tap("P1 Coin") end
    tap("P1 Start"); wait(48)
    if rb(A.select_flag) == 2 then reached = true; break end
  end
  if reached then
    log("continue -> select, fight_index=" .. rb(A.fight_index)); wait(30); tap("P1 Weak Punch")
    wait_until(in_match)
    log(string.format("RESULT after continue: fight_index=%d opponent=%s human=%d", rb(A.fight_index),
      prof.characters[rb(B[2] + A.character)], rb(B[1] + A.human)))
  else
    log("RESULT continue did not reach select (may need a coin)")
  end
end

local function test_p2()
  start_game(2)
  wait(60); force_round(B[2], B[1])
  wait_until(function() return rw(A.round_phase) == 0x0C end); wait(30)
  log(string.format("RESULT P2-side round: wins P1=%d P2=%d", rb(B[1] + A.round_wins), rb(B[2] + A.round_wins)))
end

local co = coroutine.create(MODE == "p2" and test_p2 or test_p1)
emu.registerafter(function()
  frame = frame + 1
  if keep_life then ww(keep_life + A.life, 144); ww(keep_life + A.life + 2, 144) end
  if meter_cap and rb(B[1] + A.meter) > meter_cap then wb(B[1] + A.meter, meter_cap) end
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co)
    if not ok then log("ERROR " .. tostring(err)) end
    if coroutine.status(co) == "dead" then log("DONE") end
  end
end)

gui.register(function()
  gui.text(4, 4, string.format("test %s f%d P1 meter=%d life=%d", MODE, frame, meter(1), rw(B[1] + A.life)))
end)
