-- Dev tool: log SSF2T values during normal play, for the open profile items.
-- Launch: launch_fightcade.bat ssf2t tools\playlog_ssf2t.lua
-- Log: tools/playlog_out.txt (one session per launch, appended).
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local prof = dofile(dir .. "..\\lua\\profiles\\ssf2t.lua")
local A, B = prof.addr, prof.addr.player_base
local logf = assert(io.open(dir .. "playlog_out.txt", "a"))
local frame = 0
local function log(s) logf:write(string.format("f%d %s\n", frame, s)); logf:flush() end
local function rb(a) return memory.readbyte(a) end
local function name(id) return prof.characters[id] or string.format("id%02X", id) end

log("=== session " .. os.date("%Y-%m-%d %H:%M:%S"))

local last, meter_max = {}, {0, 0}

local function ladder()
  local t = {}
  for i = 0, 15 do
    local id = rb(A.ladder + i * 2)
    if id == 0x20 then break end
    t[#t + 1] = name(id)
  end
  return table.concat(t, ", ")
end

emu.registerafter(function()
  frame = frame + 1
  local v = {
    human1 = rb(B[1] + A.human), human2 = rb(B[2] + A.human),
    fight = rb(A.fight_index), phase = memory.readword(A.round_phase),
    wins1 = rb(B[1] + A.round_wins), wins2 = rb(B[2] + A.round_wins),
    char1 = rb(B[1] + A.character), char2 = rb(B[2] + A.character),
    sel = rb(A.select_flag),
  }
  for p = 1, 2 do
    local m = rb(B[p] + A.meter)
    if m > meter_max[p] then meter_max[p] = m end
    if m < (last["meter" .. p] or 0) and (last["meter" .. p] or 0) >= 20 then
      log(string.format("P%d meter dropped %d -> %d (super used?) max so far %d", p, last["meter" .. p], m, meter_max[p]))
    end
    v["meter" .. p] = m
  end
  if v.human1 ~= last.human1 or v.human2 ~= last.human2 then
    log(string.format("human P1=%d P2=%d (fight %d)", v.human1, v.human2, v.fight))
  end
  if v.fight ~= last.fight then log(string.format("fight_index=%d", v.fight)) end
  if v.sel == 0 and last.sel and last.sel ~= 0 then
    log(string.format("picked P1=%s P2=%s", name(v.char1), name(v.char2)))
  end
  if v.phase == 0x0A and last.phase ~= 0x0A then
    log(string.format("round %d start: %s vs %s (fight %d) | ladder: %s", rb(A.round_no) + 1,
      name(v.char1), name(v.char2), v.fight, ladder()))
  end
  if v.wins1 ~= last.wins1 or v.wins2 ~= last.wins2 then
    if v.wins1 + v.wins2 > 0 then
      log(string.format("round won: wins P1=%d P2=%d | life P1=%d P2=%d | timer=%X",
        v.wins1, v.wins2, memory.readword(B[1] + A.life), memory.readword(B[2] + A.life), rb(A.round_timer)))
    end
  end
  last = v
end)

emu.registerexit(function() log(string.format("exit, meter max P1=%d P2=%d", meter_max[1], meter_max[2])) end)

gui.register(function()
  gui.text(4, 4, string.format("meter P1=%d (max %d) P2=%d (max %d)  human %d/%d  fight %d",
    last.meter1 or 0, meter_max[1], last.meter2 or 0, meter_max[2], last.human1 or 0, last.human2 or 0,
    last.fight or 0))
end)
