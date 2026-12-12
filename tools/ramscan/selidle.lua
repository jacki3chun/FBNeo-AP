-- Dev tool, any game: insert coins, press Start, then idle on the select screen.
-- Snapshots RAM every cfg.snap_every frames (default 60) for cfg.idle_seconds (default 40) to find a select timer and to
-- see whether the game auto-picks. Log: tools/ramscan/out/<rom>_selidle_<time>/
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local cfg = dofile(dir .. "games\\" .. rom .. ".lua")
local outdir = dir .. "out\\" .. rom .. "_selidle_" .. os.date("%Y%m%d_%H%M%S") .. "\\"
os.execute('mkdir "' .. outdir .. '" 2>nul')
local logf = assert(io.open(outdir .. "log.txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local want = {}
emu.registerbefore(function() joypad.set(want) end)
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(6) end
local n = 0
local function snapshot(label)
  n = n + 1
  local f = assert(io.open(outdir .. string.format("snap_%03d_%s.bin", n, label), "wb"))
  for base = 0, 0xFFFF, 0x1000 do
    local t = memory.readbyterange(0xFF0000 + base, 0x1000)
    for i = 1, #t, 1024 do f:write(string.char(unpack(t, i, math.min(i + 1023, #t)))) end
  end
  f:close()
end
local function script()
  for _, f in ipairs(cfg.coin_frames or {900, 960}) do wait(f - frame); tap("P1 Coin") end
  wait((cfg.start_frame or 1200) - frame); tap("P1 Start")
  wait(cfg.select_delay or 200)
  local every = cfg.snap_every or 60 -- frames between snapshots
  local count = math.floor((cfg.idle_seconds or 40) * 60 / every)
  for s = 0, count do
    log(string.format("s%03d char=%02X state=%02X", s, memory.readbyte(cfg.char),
      memory.readbyte(cfg.state or 0xFF8005)))
    snapshot(string.format("s%03d", s)); wait(every)
  end
  log("DONE"); logf:close()
end
local co = coroutine.create(script)
emu.registerafter(function()
  frame = frame + 1
  if coroutine.status(co) == "suspended" then coroutine.resume(co) end
end)
