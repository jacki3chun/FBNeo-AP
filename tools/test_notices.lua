-- Dev test, any game: notices must disappear. P1 idles and loses rounds; on each setback event this script
-- writes a "Trap sent!" note to inbox.txt like the client does, and logs once a second what the bridge draws.
-- Log: tools/test_out/notices_<rom>.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local rom = emu.romname()
local prof = dofile(dir .. "..\\lua\\profiles\\" .. rom .. ".lua")
local bridge = dofile(dir .. "..\\lua\\ap\\bridge.lua")
local A, B = prof.addr, prof.addr.player_base
local rb, rw = memory.readbyte, memory.readword

local out = dir .. "test_out\\"
os.execute('mkdir "' .. out .. '" 2>nul')
local data = out .. "notices_" .. rom .. "_" .. os.date("%H%M%S") .. "\\"
os.execute('mkdir "' .. data .. '" 2>nul')
local logf = assert(io.open(out .. "notices_" .. rom .. ".txt", "w"))
local frame = 0
local function log(s) logf:write(string.format("%s f%d %s\n", os.date("%H:%M:%S"), frame, s)); logf:flush() end
local function read(name)
  local f = io.open(data .. name, "r"); if not f then return "" end
  local s = f:read("*a"); f:close(); return s
end
local function write(name, s) local f = assert(io.open(data .. name, "w")); f:write(s); f:close() end
write("session.txt", "protocol=1\nseed=TEST\nslot=1\nlock_buttons=0\nlock_characters=0\nlock_super=0\nbuttons=\ncharacters=\nsuper=1\n")
bridge.init(prof, data)

local want = {}
local function wait(n) for _ = 1, n do coroutine.yield() end end
local function tap(k) want = {[k] = true}; wait(6); want = {}; wait(30) end
local function on_select()
  if prof.on_select then return prof.on_select() end
  return rb(A.select_flag) == 0x02
end

local function script()
  for i = 1, 6 do wait(900 + (i - 1) * 40 - frame); tap("P1 Coin") end
  wait(1250 - frame); tap("P1 Start")
  for _ = 1, 600 do if on_select() then break end; coroutine.yield() end
  wait(60); tap(prof.buttons[1].input:format(1))
  log("picked, idling")
  local seen, notes, inbox = 0, 0, ""
  local stuck, last_notice, same_for = 0, nil, 0
  for t = 1, 100 * 60 do
    local events = read("events.txt")
    local setbacks = select(2, events:gsub("setback ", ""))
    if setbacks > seen then
      for _ = seen + 1, setbacks do
        notes = notes + 1
        inbox = inbox .. "n" .. notes .. "|Trap sent! (round_lost)\n"
      end
      write("inbox.txt", inbox)
      log(string.format("setback #%d -> note n%d queued", setbacks, notes))
      seen = setbacks
    end
    if t % 60 == 0 then
      local s = bridge.state()
      log(string.format("  drawing: %s (left %d, queued %d)", tostring(s.notice), s.notice_left, s.queued))
      if s.notice and s.notice == last_notice and s.notice_left >= same_for then stuck = stuck + 1 end
      last_notice, same_for = s.notice, s.notice_left
    end
    coroutine.yield()
  end
  log(string.format("%d setback events, %d notes; notice timer never went up for the same notice: %s",
    seen, notes, stuck == 0 and "yes" or "NO (" .. stuck .. ")"))
  log("DONE")
end
local co = coroutine.create(script)
emu.registerbefore(function() bridge.before(want) end)
emu.registerafter(function()
  frame = frame + 1
  bridge.after()
  if coroutine.status(co) == "suspended" then
    local ok, err = coroutine.resume(co); if not ok then log("ERROR " .. tostring(err)) end
  end
end)
gui.register(function() bridge.draw() end)
