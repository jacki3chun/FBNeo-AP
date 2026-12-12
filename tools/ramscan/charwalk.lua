-- Dev tool, any game: walk the select cursor over the roster and show the hovered character id,
-- so screenshots pair each id with the name the game shows. Uses games/<rom>.lua:
--   char = address of P1's character byte, walk = list of moves (default 10 Right, Down, 10 Left).
-- Log: tools/ramscan/out/<rom>_chars.txt (one line per step: frame, id).
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local cfg = dofile(dir .. "games\\" .. rom .. ".lua")
local logf = assert(io.open(dir .. "out\\" .. rom .. "_chars.txt", "w"))
local frame = 0
local want = {}
emu.registerbefore(function() joypad.set(want) end)
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(6) end

local STEP = cfg.walk_step or 60
local function script()
  for _, f in ipairs(cfg.coin_frames or {900, 960}) do wait(f - frame); tap("P1 Coin") end
  wait((cfg.start_frame or 1200) - frame); tap("P1 Start")
  wait(cfg.select_delay or 200)
  local moves = cfg.walk
  if not moves then
    moves = {}
    for _ = 1, 10 do moves[#moves + 1] = "P1 Right" end
    moves[#moves + 1] = "P1 Down"
    for _ = 1, 10 do moves[#moves + 1] = "P1 Left" end
  end
  logf:write(string.format("f%d id=%02X\n", frame, memory.readbyte(cfg.char))); logf:flush()
  for _, m in ipairs(moves) do
    tap(m); wait(STEP - 12)
    logf:write(string.format("f%d %s id=%02X\n", frame, m, memory.readbyte(cfg.char))); logf:flush()
  end
  logf:write("DONE\n"); logf:close()
end
local co = coroutine.create(script)
emu.registerafter(function()
  frame = frame + 1
  if coroutine.status(co) == "suspended" then coroutine.resume(co) end
end)
gui.register(function()
  gui.box(150, 4, 236, 18, 0x000000FF, 0xFFFFFFFF)
  gui.text(156, 8, string.format("id = %02X", memory.readbyte(cfg.char)), 0xFFFF00FF)
end)
