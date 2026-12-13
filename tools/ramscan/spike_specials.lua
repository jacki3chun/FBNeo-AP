-- Spike, SSF2T: is there a byte in P1's player block that says "a special move started" (and which one)?
-- Ryu vs an idle P2 (versus), in round 1: idle, standing HP (a normal), then Hadoken, Shoryuken and Tatsumaki, three times each.
-- Every frame of P1's block (0x400 bytes) goes to out/specials_<rom>.bin with the phase being performed;
-- tools/ramscan/specials.py finds the bytes that change only for specials. Log: out/specials_<rom>.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local prof = dofile(dir .. "..\\..\\lua\\profiles\\" .. rom .. ".lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw = memory.readbyte, memory.readword

local out = dir .. "out\\"
os.execute('mkdir "' .. out .. '" 2>nul')
local logf = assert(io.open(out .. "specials_" .. rom .. ".txt", "w"))
local bin = assert(io.open(out .. "specials_" .. rom .. ".bin", "wb"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end

local BLOCK = 0x400
local PHASES = {idle = 0, normal = 1, hadoken = 2, shoryuken = 3, tatsu = 4}
local phase, recording = 0, false
local want = {}
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(30) end
local function on_select() return rb(A.select_flag) == 0x02 end

-- One input step: keys held for n frames
local function hold(keys, n)
  want = {}
  for _, k in ipairs(keys) do want["P1 " .. k] = true end
  wait(n)
end
local MOVES = {
  normal = {{{"Strong Punch"}, 3}},
  hadoken = {{{"Down"}, 3}, {{"Down", "Right"}, 3}, {{"Right"}, 2}, {{"Right", "Strong Punch"}, 3}},
  shoryuken = {{{"Right"}, 3}, {{"Down"}, 3}, {{"Down", "Right"}, 2}, {{"Down", "Right", "Strong Punch"}, 3}},
  tatsu = {{{"Down"}, 3}, {{"Down", "Left"}, 3}, {{"Left"}, 2}, {{"Left", "Strong Kick"}, 3}},
}
local function perform(name)
  phase = PHASES[name]
  for _, step in ipairs(MOVES[name]) do hold(step[1], step[2]) end
  want = {}
  wait(70) -- let the move play out
  phase = PHASES.idle
  wait(30)
end

local function script()
  for i = 1, 6 do wait(900 + (i - 1) * 40 - frame); tap("P1 Coin") end
  wait(1250 - frame); tap("P1 Start")
  for _ = 1, 600 do if on_select() then break end; coroutine.yield() end
  -- P2 joins (versus) and then stands still, so nothing interrupts P1's moves
  tap("P2 Start")
  wait(90)
  log("cursor on " .. tostring(prof.characters[rb(B[1] + A.character)]))
  tap("P1 Weak Punch")
  wait(20); tap("P2 Weak Punch")
  for _ = 1, 3000 do if rb(A.in_match) ~= 0 then break end; coroutine.yield() end
  wait(30)
  log("fight live, recording")
  recording = true
  wait(60)
  for round = 1, 3 do
    for _, name in ipairs({"normal", "hadoken", "shoryuken", "tatsu"}) do
      log(string.format("%s #%d (P1 life %d)", name, round, rw(B[1] + A.life)))
      perform(name)
    end
  end
  recording = false
  log("DONE")
end

local co = coroutine.create(script)
emu.registerbefore(function() joypad.set(want) end)
emu.registerafter(function()
  frame = frame + 1
  if recording then
    local bytes = {}
    for i = 0, BLOCK - 1 do bytes[#bytes + 1] = string.char(rb(B[1] + i)) end
    bin:write(string.char(phase), table.concat(bytes))
  end
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
end)
