-- Dev test: verify SSF2T profile candidates and a character lock, live.
-- Locks Ryu + E.Honda; tries to pick them (should be blocked), then picks Blanka.
-- Then loses the first fight on purpose to see continue / game over / attract flags.
-- Log: tools/verify_out.txt
local dir = debug.getinfo(1, "S").source:match("^@(.*[\\/])") or ""
local prof = dofile(dir .. "..\\lua\\profiles\\ssf2t.lua")
local A = prof.addr
local P1 = A.player_base[1]
local logf = assert(io.open(dir .. "verify_out.txt", "w"))
local function log(s) logf:write(s, "\n"); logf:flush() end

local LOCKED = {[0x00] = true, [0x01] = true}
local frame, sel_start, press, last = 0, nil, {}, {}
local function hold(b, n) press[b] = n end
local function on_select() return memory.readbyte(A.select_flag) == 0x02 end

-- Select screen plan, frames after the select screen appears.
local PLAN = {
  {30, "P1 Weak Punch"},  -- on Ryu: should be blocked
  {90, "P1 Right"}, {120, "P1 Weak Punch"},  -- Honda: blocked
  {180, "P1 Right"}, {210, "P1 Weak Punch"}, -- Blanka: picked
}

emu.registerbefore(function()
  frame = frame + 1
  if frame == 1100 or frame == 1160 then hold("P1 Coin", 8) end
  if frame == 1300 then hold("P1 Start", 8) end
  if on_select() then
    sel_start = sel_start or frame
    for _, st in ipairs(PLAN) do if frame - sel_start == st[1] then hold(st[2], 6) end end
  end
  local t = {}
  for b, n in pairs(press) do if n > 0 then t[b] = true; press[b] = n - 1 end end
  -- Character lock: on select, a locked character under the cursor can't be confirmed.
  local cur = memory.readbyte(P1 + prof.addr.character)
  if on_select() and LOCKED[cur] then
    for _, btn in ipairs(prof.buttons) do t[btn.input:format(1)] = false end
  end
  joypad.set(t)
end)

local losses_forced = 0
emu.registerafter(function()
  -- Lose every round by time-over (P1 life 1) to reach the continue screen.
  if memory.readbyte(A.in_match) ~= 0 and memory.readbyte(A.round_timer) == 0x96 and memory.readword(P1 + 0x2A) > 1 then
    memory.writeword(P1 + 0x2A, 1); memory.writeword(P1 + 0x2C, 1); memory.writebyte(A.round_timer, 1)
    losses_forced = losses_forced + 1; log("f" .. frame .. " forced P1 time-over loss")
  end
  local v = {
    mode = memory.readbyte(A.game_mode), human = memory.readbyte(P1 + A.human),
    sel = memory.readbyte(A.select_flag), stimer = memory.readbyte(A.select_timer),
    char = memory.readbyte(P1 + A.character), phase = memory.readword(A.round_phase),
    fight = memory.readbyte(A.fight_index), p2wins = memory.readbyte(A.player_base[2] + A.round_wins),
  }
  local ch = {}
  for _, k in ipairs({"mode", "human", "sel", "stimer", "char", "phase", "fight", "p2wins"}) do
    if v[k] ~= last[k] then ch[#ch + 1] = string.format("%s=%X", k, v[k]) end
  end
  if #ch > 0 then log("f" .. frame .. " " .. table.concat(ch, " ")) end
  last = v
end)

gui.register(function()
  gui.text(4, 4, string.format("verify f%d mode=%X human=%X sel=%X t=%d char=%s", frame,
    last.mode or 0, last.human or 0, last.sel or 0, last.stimer or 0,
    prof.characters[last.char or 0] or "?"))
end)
