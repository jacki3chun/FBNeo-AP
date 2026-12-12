-- Dev test: play Vampire Savior through the real bridge with the real AP client writing
-- session.txt. Uses env FBNEO_AP_DATA (the client's --data-dir). Checks the lock on the starting
-- cursor, picks an unlocked character, wins fight 1 by KO, then jumps to the last fight and wins it
-- through to the ending (clear). Log: tools/test_out/e2e_vsav.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local root = dir .. "..\\lua\\"
local prof = dofile(root .. "profiles\\vsav.lua")
local bridge = dofile(root .. "ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local data = bridge.default_datadir("vsav")
os.execute('mkdir "' .. dir .. 'test_out" 2>nul')
local logf = assert(io.open(dir .. "test_out\\e2e_vsav.txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
bridge.init(prof, data)
log("data " .. data .. " active=" .. tostring(bridge.active()))

local STATE = 0xFF8005
local want, finishing = {}, false
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function wait_until(fn, limit)
  for _ = 1, limit or 3600 do if fn() then return true end; coroutine.yield() end
  log("TIMEOUT"); return false
end
local function hold(keys, n) want = {}; for _, k in ipairs(keys) do want[k] = true end; wait(n); want = {} end
local function tap(key) hold({key}, 6); wait(10) end
local function char() return rb(B[1] + A.character) end
local function name(id) return tostring(prof.characters[id]) end

local function session_field(key)
  local f = io.open(data .. "session.txt", "r"); if not f then return "" end
  local s = f:read("*a"); f:close()
  return s:match("\n" .. key .. "=([^\r\n]*)") or ""
end

-- Win the current fight: P2 kept at 1 health, P1 at full; attack with every button (the bridge
-- releases the locked ones).
local ATTACKS = {{"P1 Right"}, {"P1 Right", "P1 Strong Punch"}, {"P1 Right", "P1 Strong Kick"},
  {"P1 Medium Punch"}, {"P1 Medium Kick"}, {"P1 Weak Punch"}, {"P1 Weak Kick"}, {"P1 Down", "P1 Strong Kick"}}
local function win_fight(n)
  wait_until(prof.in_match, 6000)
  local index = rb(A.fight_index)
  finishing = true
  for _ = 1, 600 do
    if rb(STATE) == 0x0A or rb(A.fight_index) ~= index then break end
    for _, keys in ipairs(ATTACKS) do hold(keys, 8); wait(6) end
  end
  finishing = false
  log(string.format("fight %d finished: index %d, state %02X", n, rb(A.fight_index), rb(STATE)))
end

local function test()
  wait_until(function() return frame >= 900 end)
  for _ = 1, 6 do hold({"P1 Coin"}, 6); wait(34) end
  wait(60); tap("P1 Start"); wait(200)
  local chars = {}
  for id in session_field("characters"):gmatch("%d+") do chars[tonumber(id)] = true end
  log("client says: buttons=" .. session_field("buttons") .. " characters=" .. session_field("characters"))
  local target; for id in pairs(chars) do target = id; break end
  log("target " .. name(target))
  if not chars[char()] then
    for _ = 1, 3 do tap("P1 Weak Punch"); tap("P1 Strong Kick"); wait(20) end
    log(string.format("RESULT %s locked %s: still on select after pressing buttons",
      rb(STATE) == 0x02 and "PASS" or "FAIL", name(char())))
  end
  -- Walk the egg-shaped grid (Right runs around a ring; Up/Down change rings).
  local WALK = {"P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Up",
    "P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Up", "P1 Right", "P1 Right",
    "P1 Right", "P1 Right", "P1 Down", "P1 Down", "P1 Down", "P1 Right", "P1 Right", "P1 Right",
    "P1 Right", "P1 Down", "P1 Right", "P1 Right", "P1 Right"}
  for _, step in ipairs(WALK) do
    if char() == target then break end
    tap(step); wait(10)
  end
  log("cursor on " .. name(char()))
  for _, b in ipairs({"P1 Weak Punch", "P1 Medium Punch", "P1 Strong Punch", "P1 Weak Kick",
    "P1 Medium Kick", "P1 Strong Kick"}) do
    if rb(STATE) ~= 0x02 then break end
    tap(b); wait(30)
  end
  wait_until(function() return prof.in_match() and rb(0xFF8109) < 0x63 end, 4000)
  log("fighting as " .. name(char()))
  win_fight(1)
  -- next fight: wins reset to 0 once it is set up (after the game moved the fight index on)
  wait_until(function() return rb(0xFF8109) ~= 0x63 end, 3000) -- old fight's clock
  wait_until(function() return rb(0xFF8109) == 0x63 end, 6000) -- next fight set up
  wb(A.fight_index, prof.arcade_fights - 1)
  log("jumped to fight " .. prof.arcade_fights)
  win_fight(prof.arcade_fights)
  wait_until(function() return rb(STATE) == 0x0A end, 3000)
  wait(300)
  log("ending state " .. string.format("%02X", rb(STATE)))
end

local co = coroutine.create(test)
emu.registerbefore(function() bridge.before(want) end)
emu.registerafter(function()
  frame = frame + 1
  if finishing and prof.in_match() then
    local l2 = rw(B[2] + A.life)
    if l2 > 1 and l2 < 0x8000 then ww(B[2] + A.life, 1); ww(B[2] + A.life + 2, 1) end
    ww(B[1] + A.life, prof.full_life); ww(B[1] + A.life + 2, prof.full_life)
  end
  bridge.after()
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co)
    if not ok then log("ERROR " .. tostring(err)) end
    if coroutine.status(co) == "dead" then log("DONE") end
  end
end)
gui.register(function() bridge.draw() end)
