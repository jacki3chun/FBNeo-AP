-- Dev test: play SSF2T through the real bridge with the real AP client writing session.txt.
-- Uses env FBNEO_AP_DATA (the client's --data-dir). Picks the first unlocked character, wins
-- fight 1 (round 1 perfect), fight 2, then jumps to fight 12 and clears.
-- Log: tools/test_out/e2e.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local root = dir .. "..\\lua\\"
local prof = dofile(root .. "profiles\\ssf2t.lua")
local bridge = dofile(root .. "ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local data = bridge.default_datadir("ssf2t")
local logf = assert(io.open(dir .. "test_out\\e2e.txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
bridge.init(prof, data)
log("data " .. data .. " active=" .. tostring(bridge.active()))

local want, keep_life = {}, false
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function wait_until(fn, limit)
  for _ = 1, limit or 3600 do if fn() then return true end; coroutine.yield() end
  log("TIMEOUT"); return false
end
local function hold(keys, n) want = {}; for _, k in ipairs(keys) do want[k] = true end; wait(n); want = {} end
local function tap(key) hold({key}, 6); wait(10) end
local function in_match() return rb(A.in_match) ~= 0 and rw(A.round_phase) == 0x0A end
local function round_over() return rw(A.round_phase) == 0x0C end

local function unlocked_chars()
  local f = io.open(data .. "session.txt", "r"); if not f then return {} end
  local s = f:read("*a"); f:close()
  local set = {}
  for id in (s:match("\ncharacters=([%d,]*)") or ""):gmatch("%d+") do set[tonumber(id)] = true end
  return set
end

local function win_round(perfect)
  wait_until(in_match); wait(30)
  keep_life = perfect
  ww(B[2] + A.life, 1); ww(B[2] + A.life + 2, 1)
  if not perfect then ww(B[1] + A.life, 100); ww(B[1] + A.life + 2, 100) end
  wb(A.round_timer, 1)
  wait_until(round_over); wait(30); keep_life = false
end

local function test()
  wait_until(function() return frame >= 1100 end)
  tap("P1 Coin"); tap("P1 Coin"); wait(90); tap("P1 Start")
  wait_until(function() return rb(A.select_flag) == 2 end); wait(30)
  local ok = unlocked_chars()
  local target; for id in pairs(ok) do target = id; break end
  log("unlocked characters from client: target " .. tostring(prof.characters[target]))
  -- Walk the grid: along the top row, then down and back along the bottom row.
  for _, step in ipairs({"P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Right",
    "P1 Down", "P1 Left", "P1 Left", "P1 Left", "P1 Left", "P1 Left", "P1 Left", "P1 Left"}) do
    if rb(B[1] + A.character) == target then break end
    tap(step)
  end
  log("cursor on " .. tostring(prof.characters[rb(B[1] + A.character)]))
  tap("P1 Weak Punch")
  wait_until(in_match)
  log("fighting as " .. tostring(prof.characters[rb(B[1] + A.character)]))
  win_round(true); win_round(false)           -- fight 1
  win_round(false); win_round(false)          -- fight 2
  wait_until(in_match, 5000); wb(A.fight_index, prof.arcade_fights - 1)
  win_round(false); win_round(false)          -- "fight 12" -> clear
  wait(120)
end

local co = coroutine.create(test)
emu.registerbefore(function() bridge.before(want) end)
emu.registerafter(function()
  frame = frame + 1
  if keep_life then ww(B[1] + A.life, 144); ww(B[1] + A.life + 2, 144) end
  bridge.after()
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co)
    if not ok then log("ERROR " .. tostring(err)) end
    if coroutine.status(co) == "dead" then log("DONE") end
  end
end)
gui.register(function() bridge.draw() end)
