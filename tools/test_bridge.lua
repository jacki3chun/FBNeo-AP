-- Dev test: drive SSF2T through the AP bridge with a fake client session.
-- Data folder: tools/test_out/apdata/ (written fresh). Log: tools/test_out/bridge.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local root = dir .. "..\\lua\\"
local prof = dofile(root .. "profiles\\ssf2t.lua")
local bridge = dofile(root .. "ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local out = dir .. "test_out\\"
local data = out .. "apdata_" .. os.date("%H%M%S") .. "\\"
os.execute('mkdir "' .. data .. '" 2>nul')
local logf = assert(io.open(out .. "bridge.txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local function write(name, text) local f = assert(io.open(data .. name, "w")); f:write(text); f:close() end

-- Fake client: only MP, only Blanka, super locked.
local function session(buttons)
  write("session.txt", "protocol=1\nseed=TEST\nslot=1\nlock_buttons=1\nlock_characters=1\nlock_super=1\n" ..
    "buttons=" .. buttons .. "\ncharacters=2\nsuper=0\n")
end
session("MP")
write("inbox.txt", "1|Received Medium Punch from yourself\n")
bridge.init(prof, data)
log("data folder " .. data)

local want = {}
local keep_life = false
local results = {}
local function result(name, ok, detail)
  results[#results + 1] = name
  log(string.format("%s %s %s", ok and "PASS" or "FAIL", name, detail or ""))
end

local function wait(n) for _ = 1, n do coroutine.yield() end end
local function wait_until(fn, limit)
  for _ = 1, limit or 3600 do if fn() then return true end; coroutine.yield() end
  log("TIMEOUT"); return false
end
local function hold(keys, n) want = {}; for _, k in ipairs(keys) do want[k] = true end; wait(n); want = {} end
local function tap(key) hold({key}, 6); wait(6) end
local function in_match() return rb(A.in_match) ~= 0 and rw(A.round_phase) == 0x0A end
local function p1state() return rb(B[1] + 3) end

-- Press a button a few times; true if P1 went into a normal attack (state 0x0A).
local function attacks_with(btn)
  local seen = {}
  for _ = 1, 6 do
    wait_until(function() return p1state() == 0x00 end, 180) -- press only from neutral
    hold({btn}, 4)
    for _ = 1, 20 do
      seen[string.format("%X", p1state())] = true
      if p1state() == 0x0A then wait(30); return true end
      coroutine.yield()
    end
  end
  local t = {}; for k in pairs(seen) do t[#t + 1] = k end
  log(btn .. ": states seen " .. table.concat(t, ","))
  return false
end

local function events()
  local f = io.open(data .. "events.txt", "r"); if not f then return "" end
  local s = f:read("*a"); f:close(); return s
end

local function force_round(winner, loser, winner_life)
  ww(B[loser] + A.life, 1); ww(B[loser] + A.life + 2, 1)
  if winner_life then ww(B[winner] + A.life, winner_life); ww(B[winner] + A.life + 2, winner_life) end
  wb(A.round_timer, 1)
end

local function test()
  wait_until(function() return frame >= 1100 end)
  tap("P1 Coin"); wait(30); tap("P1 Coin"); wait(30); tap("P1 Coin"); wait(100)
  tap("P1 Start")
  wait_until(function() return rb(A.select_flag) == 2 end); wait(30)

  -- Character lock: Ryu (cursor start) is locked.
  tap("P1 Weak Punch"); wait(60)
  result("locked Ryu can't be picked", rb(A.select_flag) == 2)
  tap("P1 Right"); wait(20); tap("P1 Right"); wait(20)
  result("cursor on Blanka", rb(B[1] + A.character) == 2)
  tap("P1 Weak Punch")
  result("Blanka can be picked", wait_until(function() return rb(A.select_flag) ~= 2 end, 240))
  wait_until(in_match)

  -- P2 Start is blocked (there are credits left).
  tap("P2 Start"); wait(120)
  result("P2 Start blocked", rb(B[2] + A.human) == 0 and in_match())

  -- Button locks: LP locked, MP unlocked.
  keep_life = true
  result("locked LP does nothing", not attacks_with("P1 Weak Punch"))
  result("unlocked MP attacks", attacks_with("P1 Medium Punch"))

  -- Meter cap.
  wb(B[1] + A.meter, 48); wait(3)
  result("meter capped at 47", rb(B[1] + A.meter) == 47, "reads " .. rb(B[1] + A.meter))

  -- Unlock LP mid-match through the session file.
  session("MP,LP"); wait(40)
  result("LP works after unlock", attacks_with("P1 Weak Punch"))

  -- Round 1 perfect, round 2 normal -> round x2 + fight n=1.
  force_round(1, 2); wait_until(function() return rw(A.round_phase) == 0x0C end); wait(30)
  keep_life = false
  wait_until(in_match); wait(30)
  force_round(1, 2, 100); wait_until(function() return rw(A.round_phase) == 0x0C end); wait(30)
  local ev = events()
  result("event round perfect", ev:find("round fight=1 round=1 char=2 opp=%d+ perfect=1") ~= nil)
  result("event round normal", ev:find("round fight=1 round=2 char=2 opp=%d+ perfect=0") ~= nil)
  result("event fight 1", ev:find("fight n=1 char=2 opp=%d+") ~= nil)

  -- Fight 2: make it the final fight, win -> fight n=12 + clear.
  wait_until(in_match, 5000)
  wb(A.fight_index, prof.arcade_fights - 1); wait(30)
  for r = 1, 2 do
    force_round(1, 2); wait_until(function() return rw(A.round_phase) == 0x0C end); wait(30)
    if r == 1 then wait_until(in_match); wait(30) end
  end
  ev = events()
  result("event fight 12", ev:find("fight n=12 char=2") ~= nil)
  result("event clear", ev:find("clear char=2") ~= nil)

  -- Inbox notice was consumed.
  local f = io.open(data .. "inbox_done.txt", "r"); local done = f and f:read("*a") or ""; if f then f:close() end
  result("inbox notice shown", done:find("^1") ~= nil)
  log("events.txt:\n" .. events())
end

local last_m = nil
local co = coroutine.create(test)
emu.registerbefore(function() bridge.before(want) end)
emu.registerafter(function()
  frame = frame + 1
  if keep_life then ww(B[1] + A.life, 144); ww(B[1] + A.life + 2, 144) end
  -- Watch the in_match byte during the fighting phase.
  local m = rb(A.in_match)
  if rw(A.round_phase) == 0x0A and m ~= last_m then log(string.format("phase A: in_match byte=%X", m)) end
  last_m = m
  bridge.after()
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co)
    if not ok then log("ERROR " .. tostring(err)) end
    if coroutine.status(co) == "dead" then log("DONE") end
  end
end)
gui.register(function() bridge.draw() end)
