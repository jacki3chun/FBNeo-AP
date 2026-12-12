-- Dev tool, any game: passive logger for normal play. Presses nothing.
-- Logs and snapshots RAM when a health bar empties or refills and when the round timer restarts.
-- Press M to save a marked snapshot (e.g. on the select screen).
-- Settings: tools/ramscan/games/<rom>.lua. Output: tools/ramscan/out/<rom>_play_<time>/
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local cfg = dofile(dir .. "games\\" .. rom .. ".lua")
local outdir = dir .. "out\\" .. rom .. "_play_" .. os.date("%Y%m%d_%H%M%S") .. "\\"
os.execute('mkdir "' .. outdir .. '" 2>nul')
local logf = assert(io.open(outdir .. "log.txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local rb, rw = memory.readbyte, memory.readword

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
local function life(p) local v = rw(P[p] + cfg.life); return v >= 0x8000 and v - 0x10000 or v end
local function timer() return cfg.timer_size == 2 and rw(cfg.timer) or rb(cfg.timer) end

local last = {}
local last_mark = -100
local message, message_left = "", 0

emu.registerafter(function()
  frame = frame + 1
  local l1, l2, t = life(1), life(2), timer()
  for p, l in ipairs({l1, l2}) do
    local prev = last["l" .. p]
    if prev then
      if l <= 0 and prev > 0 then
        log(string.format("P%d bar empty (life %d/%d timer %d)", p, l1, l2, t))
        snapshot(string.format("P%d_empty", p))
      elseif l - prev > 40 then
        -- Health jumped up: a fresh bar (some games refill within one frame, never showing 0).
        log(string.format("P%d health jumped %d -> %d (timer %d)", p, prev, l, t))
        snapshot(string.format("P%d_refill", p))
      end
    end
    last["l" .. p] = l
  end
  if last.t and t == cfg.timer_start and last.t ~= t then
    log(string.format("timer restarted (life %d/%d)", l1, l2)); snapshot("timer_start")
  end
  last.t = t
  if frame % 600 == 0 then snapshot(string.format("t%05d", frame)) end -- every 10 s, safety net
  local keys = input.get()
  if keys.M and frame - last_mark > 30 then
    last_mark = frame; log("marked by player"); snapshot("mark")
    message, message_left = "snapshot saved", 90
  end
end)

gui.register(function()
  gui.text(4, 214, string.format("AP watch: life %d/%d  t=%d  snaps=%d  (M = mark)",
    last.l1 or 0, last.l2 or 0, last.t or 0, nsnap), 0xC0C0C0FF)
  if message_left > 0 then message_left = message_left - 1; gui.text(160, 100, message, 0xFFFF80FF) end
end)
