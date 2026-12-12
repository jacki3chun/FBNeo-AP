-- Dev tool, any game: drive arcade mode and dump RAM snapshots for finding addresses offline.
-- Game settings come from tools/ramscan/games/<rom>.lua (player blocks, health, round timer).
-- Rounds are detected from the timer counting down; each round is forced to a time-over win
-- (winner order in cfg.winners, default all P1). Output: tools/ramscan/out/<rom>_<time>/
--   log.txt, snap_NNN_<label>.bin (64 KB of 0xFF0000-0xFFFFFF), plus input names.
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local cfg = dofile(dir .. "games\\" .. rom .. ".lua")
local outdir = dir .. "out\\" .. rom .. "_" .. os.date("%Y%m%d_%H%M%S") .. "\\"
os.execute('mkdir "' .. outdir .. '" 2>nul')
local logf = assert(io.open(outdir .. "log.txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local nsnap = 0
local function snapshot(label)
  nsnap = nsnap + 1
  local name = string.format("snap_%03d_%s.bin", nsnap, label)
  local f = assert(io.open(outdir .. name, "wb"))
  for base = 0, 0xFFFF, 0x1000 do
    local t = memory.readbyterange(0xFF0000 + base, 0x1000)
    for i = 1, #t, 1024 do f:write(string.char(unpack(t, i, math.min(i + 1023, #t)))) end
  end
  f:close(); log("  -> " .. name)
end

local P = {cfg.p1, cfg.p2}
local function life(p) return rw(P[p] + cfg.life) end
local function timer() return cfg.timer_size == 2 and rw(cfg.timer) or rb(cfg.timer) end

-- Inputs held by the coroutine.
local want = {}
emu.registerbefore(function() joypad.set(want) end)
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function hold(keys, n) want = {}; for _, k in ipairs(keys) do want[k] = true end; wait(n); want = {} end
local function tap(k) hold({k}, 6); wait(10) end

-- Round tracking from the timer: "live" while it keeps counting down.
local live, last_timer, last_tick, round_no = false, nil, -1000, 0
local finishing = nil -- winner (1/2) while a round is being finished by a real hit
local bars, was_negative, pause_until = 0, {false, false}, nil
local hold_select = nil        -- {addr, value, size} held each frame while set
local watch_max = {}           -- per round: max value of each cfg.watch entry
local last_state = nil
local last_change = {}

local function script()
  wait(60)
  local names = {}
  for k in pairs(joypad.get()) do names[#names + 1] = k end
  table.sort(names); log("inputs: " .. table.concat(names, ", "))
  if cfg.attract_frame then wait(cfg.attract_frame - frame); snapshot("attract") end
  for _, f in ipairs(cfg.coin_frames or {900, 960, 1020}) do wait(f - frame); tap("P1 Coin") end
  wait((cfg.start_frame or 1200) - frame); tap("P1 Start")
  wait(cfg.select_delay or 200)
  snapshot("sel0")
  for i, step in ipairs(cfg.select_moves or {"P1 Right", "P1 Right", "P1 Down"}) do
    tap(step); wait(30); snapshot("sel" .. i)
  end
  -- Optional select-timer test: hold an address at a value for some seconds, then let go.
  local h = cfg.select_hold
  if h then
    log(string.format("holding %06X at %d for %d s", h.addr, h.value, h.seconds))
    hold_select = h
    for s = 1, h.seconds do
      wait(60)
      if s % 5 == 0 then log(string.format("  hold s%d state=%02X", s, rb(cfg.state or 0))) end
    end
    hold_select = nil; log("hold released"); snapshot("sel_hold_end")
    for s = 1, h.after or 0 do
      wait(60)
      if s % 5 == 0 then log(string.format("  after s%d state=%02X", s, rb(cfg.state or 0))) end
    end
  end
  -- Between rounds: press the pick button (and now and then coin + Start, for continue screens).
  -- During a round that P1 must win: walk forward and attack until a hit lands.
  local idle = 0
  local ATTACKS = {{"P1 Right"}, {"P1 Right", "P1 Strong Punch"}, {"P1 Down", "P1 Strong Kick"},
    {"P1 Right"}, {"P1 Strong Kick"}, {"P1 Down", "P1 Weak Kick"}}
  while true do
    if live and finishing == 1 then
      for _, keys in ipairs(ATTACKS) do hold(keys, 8); wait(8) end
    elseif not live then
      idle = idle + 1
      if idle % 6 == 0 then tap("P1 Coin"); tap("P1 Coin"); tap("P1 Start") end
      tap(cfg.pick or "P1 Weak Punch"); wait(90)
    else
      wait(10)
    end
  end
end
local co = coroutine.create(script)

emu.registerafter(function()
  frame = frame + 1
  if hold_select then
    if (hold_select.size or 1) == 2 then ww(hold_select.addr, hold_select.value)
    else wb(hold_select.addr, hold_select.value) end
  end
  if cfg.state then
    local st = rb(cfg.state)
    if st ~= last_state then log(string.format("state %02X -> %02X", last_state or 0, st)); last_state = st end
  end
  -- cfg.log_changes: addresses whose every change is logged (with the fight index and state)
  for _, a in ipairs(cfg.log_changes or {}) do
    local v = rb(a)
    if last_change[a] ~= nil and v ~= last_change[a] then
      log(string.format("%06X %02X -> %02X (fight %d, state %02X, life %d/%d)", a, last_change[a], v,
        rb(0xFF8115), rb(cfg.state or 0), life(1), life(2)))
    end
    last_change[a] = v
  end
  for _, w in ipairs(cfg.watch or {}) do
    local v = (w.size or 1) == 2 and rw(w.addr) or rb(w.addr)
    if live and (watch_max[w.name] == nil or v > watch_max[w.name]) then watch_max[w.name] = v end
  end
  local t = timer()
  if last_timer and t < last_timer and t > 0 then last_tick = frame end
  if t ~= last_timer and (t == cfg.timer_start or t <= 2) then log(string.format("timer=%X", t)) end
  last_timer = t
  local now_live = frame - last_tick < 90
  if now_live and not live then
    round_no = round_no + 1
    log(string.format("round %d live: life %d/%d", round_no, life(1), life(2)))
    snapshot(string.format("r%02d_live", round_no))
    live, live_since = true, frame
  elseif live and not now_live then
    live = false; log(string.format("round %d over: life %d/%d", round_no, life(1), life(2)))
    for _, w in ipairs(cfg.watch or {}) do
      log(string.format("  max %s = %d", w.name, watch_max[w.name] or -1)); watch_max[w.name] = nil
    end
    end_frame = frame
  end
  -- Real KO (default): 3 s into each round, hold the loser at 1 health and the winner at full
  -- until a hit lands. Other finishes: "timeover", "ko" (health to 0).
  if live and frame - live_since == 180 and (cfg.finish or "hit") == "hit" then
    finishing = (cfg.winners or {})[round_no] or 1
    log(string.format("round %d: finishing by hit, winner P%d", round_no, finishing))
  end
  if finishing and not live then finishing = nil end
  -- Bar breaks (KO of one health bar): health goes negative. Snapshot each, then pause the
  -- finishing for a while so the next break is separate (games like VSAV keep fighting).
  for p = 1, 2 do
    local negative = life(p) >= 0x8000
    if negative and not was_negative[p] then
      bars = bars + 1
      log(string.format("bar break %d: P%d health gone (life %d/%d)", bars, p, life(1), life(2)))
      snapshot(string.format("bar%02d_P%d", bars, p)); pause_until = frame + 300
    end
    was_negative[p] = negative
  end
  if pause_until and frame == pause_until then snapshot(string.format("bar%02d_after", bars)) end
  if finishing and (not pause_until or frame >= pause_until) then
    local loser = 3 - finishing
    local l = life(loser)
    if l > 1 and l < 0x8000 then ww(P[loser] + cfg.life, 1); ww(P[loser] + cfg.life + (cfg.life_backup or 2), 1) end
    if cfg.life_max then
      ww(P[finishing] + cfg.life, cfg.life_max); ww(P[finishing] + cfg.life + (cfg.life_backup or 2), cfg.life_max)
    end
  end
  if live and frame - live_since == 180 and (cfg.finish or "hit") ~= "hit" then
    local winner = (cfg.winners or {})[round_no] or 1
    local loser = 3 - winner
    if cfg.finish == "ko" then
      -- Health to 0: some games end the round on their own, without a hit.
      ww(P[loser] + cfg.life, 0); ww(P[loser] + cfg.life + (cfg.life_backup or 2), 0)
      log(string.format("round %d: loser health set to 0, winner P%d", round_no, winner))
    else
      ww(P[loser] + cfg.life, 1); ww(P[loser] + cfg.life + (cfg.life_backup or 2), 1)
      if cfg.timer_size == 2 then ww(cfg.timer, 1) else wb(cfg.timer, 1) end
      log(string.format("round %d: forced time-over, winner P%d", round_no, winner))
    end
  end
  if end_frame and frame - end_frame == 120 then
    snapshot(string.format("r%02d_end", round_no)); end_frame = nil
  end
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
  if frame == (cfg.stop_frame or 9000) then log("DONE") end
end)

gui.register(function()
  gui.text(4, 4, string.format("scan %s f%d live=%s round=%d t=%X life %d/%d", rom, frame, tostring(live),
    round_no, last_timer or 0, life(1), life(2)))
end)
