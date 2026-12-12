-- Dev tool: drive SSF2T through coin -> select -> fights and dump RAM snapshots
-- whenever the game state changes, for finding addresses offline.
-- Output: tools/ramscan/out/<timestamp>/ (log.txt + snap_*.bin, 64 KB of 0xFF0000-0xFFFFFF).
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local outdir = dir .. "out\\" .. os.date("%Y%m%d_%H%M%S") .. "\\"
os.execute('mkdir "' .. outdir .. '" 2>nul')
local logf = assert(io.open(outdir .. "log.txt", "w"))
local function log(s) logf:write(s, "\n"); logf:flush() end

local RAM, RAMLEN = 0xFF0000, 0x10000
local P1, P2 = 0xFF844E, 0xFF884E
local WATCH = { -- name, address, size
  {"gstate", 0xFF8008, 2}, {"match", 0xFF847F, 1},
  {"p1sel", P1 + 0x80, 1}, {"p1char", P1 + 0x391, 1},
  {"p2char", P2 + 0x391, 1}, {"p1life", P1 + 0x2A, 2}, {"p2life", P2 + 0x2A, 2},
  {"timer", 0xFF8DCE, 1},
}

local function rd(a, n) return n == 2 and memory.readword(a) or memory.readbyte(a) end

local nsnap = 0
local function snapshot(label)
  nsnap = nsnap + 1
  local name = string.format("snap_%03d_%s.bin", nsnap, label)
  local f = assert(io.open(outdir .. name, "wb"))
  for base = 0, RAMLEN - 1, 0x1000 do
    local t = memory.readbyterange(RAM + base, 0x1000)
    local parts = {}
    for i = 1, #t, 1024 do parts[#parts + 1] = string.char(unpack(t, i, math.min(i + 1023, #t))) end
    f:write(table.concat(parts))
  end
  f:close()
  log(string.format("  -> %s", name))
end

local frame, last, inmatch_frames, killed = 0, {}, 0, false
local press = {} -- input name -> frames left to hold

local function hold(btn, n) press[btn] = n end

-- Select screen: move the cursor with a snapshot before/after each move.
local SELECT_STEPS = { {1450, nil, "sel0"}, {1460, "P1 Right"}, {1500, nil, "sel1"},
  {1510, "P1 Right"}, {1550, nil, "sel2"}, {1560, "P1 Down"}, {1600, nil, "sel3"} }
local MASH_FROM = 1620
-- Winner of each round in order (P1 or P2); a P2 round win is a P1 time-over loss.
local ROUND_WINNERS = {"P1", "P1", "P2", "P1", "P1", "P1", "P1"}
local round_no = 0

emu.registerbefore(function()
  frame = frame + 1
  -- Timeline: coin, start, then mash LP (skips screens, picks the cursor's character).
  if frame == 1100 or frame == 1160 then hold("P1 Coin", 8) end
  if frame == 1300 then hold("P1 Start", 8) end
  for _, st in ipairs(SELECT_STEPS) do
    if st[1] == frame and st[2] then hold(st[2], 6) end
  end
  if frame > MASH_FROM and frame % 180 == 0 and rd(0xFF847F, 1) == 0 then hold("P1 Weak Punch", 6) end
  local t = {}
  for b, n in pairs(press) do
    if n > 0 then t[b] = true; press[b] = n - 1 end
  end
  joypad.set(t)
end)

emu.registerafter(function()
  -- In a match: after 3 s, force a time-over win for P1 (P2 life 1, timer 1).
  if rd(0xFF847F, 1) ~= 0 then
    inmatch_frames = inmatch_frames + 1
    if inmatch_frames == 180 and not killed then
      round_no = round_no + 1
      local loser = (ROUND_WINNERS[round_no] or "P1") == "P1" and P2 or P1
      memory.writeword(loser + 0x2A, 1); memory.writeword(loser + 0x2C, 1)
      memory.writebyte(0xFF8DCE, 1); killed = true
      log(string.format("f%d round %d: force time-over, winner %s", frame, round_no,
        ROUND_WINNERS[round_no] or "P1"))
    end
  else
    inmatch_frames, killed = 0, false
  end
  for _, st in ipairs(SELECT_STEPS) do
    if st[1] == frame and st[3] then log("f" .. frame .. " " .. st[3]); snapshot(st[3]) end
  end
  -- Log watched values on change; snapshot when gstate changes.
  local changed, gchanged = {}, false
  for _, w in ipairs(WATCH) do
    local v = rd(w[2], w[3])
    if last[w[1]] ~= v and not (w[1]:find("life") or w[1] == "timer") then
      changed[#changed + 1] = string.format("%s=%X", w[1], v)
      if w[1] == "gstate" or w[1] == "match" then gchanged = true end
    end
    last[w[1]] = v
  end
  if #changed > 0 then
    log(string.format("f%d %s | p1life=%d p2life=%d timer=%X", frame, table.concat(changed, " "),
      last.p1life, last.p2life, last.timer))
    if gchanged then snapshot(string.format("f%d_g%X_m%X", frame, last.gstate, last.match)) end
  end
end)

gui.register(function()
  gui.text(4, 4, string.format("ramscan f%d g=%X m=%X snaps=%d", frame, last.gstate or 0, last.match or 0, nsnap))
end)
