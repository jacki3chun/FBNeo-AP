-- Dev test, Vampire Savior: activating Dark Force (LP+LK with a Special Stock) must not count as a lost fight.
-- Logs the P1 "playing" flag (0xFF87B0), life and stocks each time they change, and any lost/setback event.
-- Log: tools/test_out/darkforce_vsav.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local prof = dofile(dir .. "..\\lua\\profiles\\vsav.lua")
local bridge = dofile(dir .. "..\\lua\\ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw, wb = memory.readbyte, memory.readword, memory.writebyte

local out = dir .. "test_out\\"
os.execute('mkdir "' .. out .. '" 2>nul')
local data = out .. "darkforce_" .. os.date("%H%M%S") .. "\\"
os.execute('mkdir "' .. data .. '" 2>nul')
local logf = assert(io.open(out .. "darkforce_vsav.txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local function read(name)
  local f = io.open(data .. name, "r"); if not f then return "" end
  local s = f:read("*a"); f:close(); return s
end
local f = assert(io.open(data .. "session.txt", "w"))
f:write("protocol=1\nseed=TEST\nslot=1\nlock_buttons=0\nlock_characters=0\nlock_super=0\nbuttons=\ncharacters=\nsuper=1\n")
f:close()
bridge.init(prof, data)

local want = {}
local watching = false
local last = {}
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(30) end
local function life() return rw(B[1] + A.life) end

local function script()
  for i = 1, 6 do wait(900 + (i - 1) * 40 - frame); tap("P1 Coin") end
  wait(1250 - frame); tap("P1 Start")
  for _ = 1, 600 do if prof.on_select() then break end; coroutine.yield() end
  wait(60); tap("P1 Weak Punch")
  for _ = 1, 3000 do if bridge.in_match() and life() >= prof.full_life then break end; coroutine.yield() end
  wait(120)
  watching = true
  for try = 1, 3 do
    wb(0xFF8509, 1) -- one Special Stock
    wait(2)
    log(string.format("try %d: LP+LK with stocks %d, flag %02X, life %d", try, rb(0xFF8509), rb(0xFF87B0), life()))
    want = {["P1 Weak Punch"] = true, ["P1 Weak Kick"] = true}; wait(4); want = {}
    wait(10 * 60) -- Dark Force runs for a few seconds
  end
  watching = false
  local events = read("events.txt")
  local lost = select(2, events:gsub("lost ", "")) + select(2, events:gsub("setback ", ""))
  log("events: " .. (events == "" and "(none)" or events:gsub("\n", " | ")))
  log((lost == 0 and "PASS" or "FAIL") .. " no lost/setback event from Dark Force")
  log("DONE")
end

local co = coroutine.create(script)
emu.registerbefore(function() bridge.before(want) end)
emu.registerafter(function()
  frame = frame + 1
  bridge.after()
  if watching then
    local now = {flag = rb(0xFF87B0), stocks = rb(0xFF8509), state = rb(0xFF8005)}
    for k, v in pairs(now) do
      if last[k] ~= nil and last[k] ~= v then
        log(string.format("  %s %02X -> %02X (life %d, P2 life %d)", k, last[k], v, life(), rw(B[2] + A.life)))
      end
      last[k] = v
    end
  end
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
end)
gui.register(function() bridge.draw() end)
