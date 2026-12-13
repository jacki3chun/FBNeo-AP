-- Spike, SSF2T: can a locked special be stopped cleanly? Ryu vs an idle P2 (versus).
-- P1 +0x003 is the action state (0x0C = special move), +0x088 the special (Ryu: 0 Hadoken, 2 Tatsu, 4 Shoryuken).
-- Hadoken x2 unlocked (control), then Hadoken x3 locked (state put back to standing the frame it starts),
-- then Shoryuken (still unlocked). P2's life shows whether a Hadoken came out. Log: out/block_special_<rom>.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local prof = dofile(dir .. "..\\..\\lua\\profiles\\" .. rom .. ".lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw, wb = memory.readbyte, memory.readword, memory.writebyte

local out = dir .. "out\\"
os.execute('mkdir "' .. out .. '" 2>nul')
local logf = assert(io.open(out .. "block_special_" .. rom .. ".txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("%s f%d %s\n", os.date("%H:%M:%S"), frame, s)); logf:flush() end

local STATE, MOVE = B[1] + 0x003, B[1] + 0x088
local locked = {}   -- special ids blocked right now
local blocked = 0
local want = {}
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(30) end
local function hold(keys, n) want = {}; for _, k in ipairs(keys) do want["P1 " .. k] = true end; wait(n) end
local MOVES = {
  hadoken = {{{"Down"}, 3}, {{"Down", "Right"}, 3}, {{"Right"}, 2}, {{"Right", "Strong Punch"}, 3}},
  shoryuken = {{{"Right"}, 3}, {{"Down"}, 3}, {{"Down", "Right"}, 2}, {{"Down", "Right", "Strong Punch"}, 3}},
}
local function perform(name, tag)
  local p2 = rw(B[2] + A.life)
  local before = blocked
  for _, step in ipairs(MOVES[name]) do hold(step[1], step[2]) end
  want = {}
  wait(150) -- a fireball crosses the screen
  log(string.format("%s %s: P2 life %d -> %d, blocked %d, P1 state now %02X", name, tag, p2, rw(B[2] + A.life),
    blocked - before, rb(STATE)))
  wait(60)
end

local function script()
  for i = 1, 6 do wait(900 + (i - 1) * 40 - frame); tap("P1 Coin") end
  wait(1250 - frame); tap("P1 Start")
  for _ = 1, 600 do if rb(A.select_flag) == 0x02 then break end; coroutine.yield() end
  tap("P2 Start"); wait(90)
  tap("P1 Weak Punch"); wait(20); tap("P2 Weak Punch")
  for _ = 1, 3000 do if rb(A.in_match) ~= 0 then break end; coroutine.yield() end
  wait(90)
  log("fight live")
  perform("hadoken", "unlocked #1"); perform("hadoken", "unlocked #2")
  locked[0] = true
  log("Hadoken locked")
  for i = 1, 3 do perform("hadoken", "LOCKED #" .. i) end
  perform("shoryuken", "unlocked")
  log("DONE")
end

local co = coroutine.create(script)
emu.registerbefore(function() joypad.set(want) end)
emu.registerafter(function()
  frame = frame + 1
  -- the block: a locked special is turned back into standing on its first frame
  if rb(STATE) == 0x0C and locked[rb(MOVE)] then
    wb(STATE, 0x00)
    blocked = blocked + 1
  end
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
end)
