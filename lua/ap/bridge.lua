-- FBNeo-AP bridge: applies Archipelago unlocks to a running game and reports results.
-- Game-agnostic: everything game-specific comes from a profile (lua/profiles/<rom>.lua).
--
-- Files in the data folder (%APPDATA%\FBNeo-AP\<rom>\, or env FBNEO_AP_DATA):
--   session.txt     written by the client: key=value settings and unlocks. AP mode while it exists.
--                   protocol, seed, slot, lock_buttons, lock_characters, lock_super (0/1),
--                   buttons=LP,MP,...  characters=<id>,<id>,...  super=0/1 (for everyone)
--                   super_chars=<id>,... (per_character mode: Super Combo only for these characters)
--   events.txt      appended here: what happened, one line each ("<type> key=value ...").
--                   round  fight=<n> round=<r> char=<id> opp=<id> perfect=0/1
--                   fight  n=<n> char=<id> opp=<id>        (arcade fight n won, 1-based)
--                   clear  char=<id>                       (final fight won)
--                   lost   n=<n> char=<id> opp=<id> dl=0/1 (arcade fight n lost; dl=1: a DeathLink
--                          hit this fight, so the client doesn't send a death back)
--   inbox.txt       written by the client: notices to show, "<id>|<text>" per line.
--   inbox_done.txt  appended here: ids of notices already shown.
--   deaths.txt      written by the client: DeathLinks received, "<id>|<source>" per line. Each drops
--                   P1 to 1 health in the next live round.
--   deaths_done.txt appended here: ids of deaths taken.
--   effects.txt     written by the client: traps and gift boosts, "<id>|<kind>|<source>" per line.
--                   hit (-10% life), drain (meter emptied), jam (a button dead 20 s),
--                   reverse (left/right swapped 15 s), heal (+30% life), charge (meter filled),
--                   cpu_hit (CPU -15% life, never a KO), cpu_drain (CPU meter emptied).
--                   Applied one at a time in a live round. Boosts wait until they help: heal until
--                   P1 has lost 30%, charge until P1's meter isn't full, cpu_drain until the CPU has meter.
--   effects_done.txt appended here: ids of effects applied.
-- More events: setback (round lost; Vampire Savior: fight lost), success (perfect round; VSAV: fight
-- won), both with why=<text>. The client sends traps on them (send_traps).
local M = {}

local PROTOCOL = 1
local POLL_FRAMES = 30
local NOTICE_FRAMES = 240

local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local prof, A, B, datadir
local session, session_text = nil, nil
local unlocked_buttons, unlocked_chars, super_unlocked, super_chars = {}, {}, true, nil
local frame = 0
local prev = {}
local notices, shown = {}, {}
local deaths_taken, pending_deaths, death_this_fight = {}, 0, false
local effects_taken, pending_effects, effect_wait = {}, {}, 0
local jam_button, jam_until, reverse_until = nil, 0, 0
local JAM_FRAMES, REVERSE_FRAMES, EFFECT_GAP = 20 * 60, 15 * 60, 90
local EFFECT_NAMES = {hit = "Hit Trap", drain = "Meter Drain", jam = "Button Jam", reverse = "Reversed Controls",
  heal = "Health Boost", charge = "Meter Boost", cpu_hit = "CPU Hit", cpu_drain = "CPU Meter Drain"}
local current_notice, notice_left = nil, 0
local status = ""
local fighting, select_locked = false, false -- computed in after(), used by draw()

-- ---------- files ----------

local function read_file(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end

local function append_line(path, line)
  local f = io.open(path, "a")
  if f then f:write(line, "\n"); f:close() end
end

local function ensure_dir(path)
  local probe = io.open(path .. ".probe", "w")
  if probe then probe:close(); os.remove(path .. ".probe"); return end
  os.execute('mkdir "' .. path:gsub("\\$", "") .. '" 2>nul')
end

local function split_set(value, numeric)
  local set = {}
  for item in (value or ""):gmatch("[^,%s]+") do
    if numeric then set[tonumber(item)] = true else set[item] = true end
  end
  return set
end

local function parse_session(text)
  local s = {}
  for line in text:gmatch("[^\r\n]+") do
    local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
    if k then s[k] = v end
  end
  if tonumber(s.protocol) ~= PROTOCOL then return nil end
  return s
end

local function poll_session()
  local text = read_file(datadir .. "session.txt")
  if text == session_text then return end
  session_text = text
  session = text and parse_session(text) or nil
  if not session then
    status = text and "AP: session file is from another version" or "AP: waiting for the client"
    return
  end
  local all = session.lock_buttons == "0"
  unlocked_buttons = {}
  local granted = split_set(session.buttons)
  for _, b in ipairs(prof.buttons) do unlocked_buttons[b.id] = all or granted[b.id] or false end
  unlocked_chars = session.lock_characters == "0" and setmetatable({}, {__index = function() return true end})
    or split_set(session.characters, true)
  super_unlocked = session.lock_super == "0" or session.super == "1"
  super_chars = session.super_chars and split_set(session.super_chars, true) or nil
  status = "AP: connected"
end

local function poll_inbox()
  local text = read_file(datadir .. "inbox.txt")
  if not text then return end
  for line in text:gmatch("[^\r\n]+") do
    local id, msg = line:match("^([^|]+)|(.*)$")
    if id and not shown[id] then
      shown[id] = true
      notices[#notices + 1] = msg
      append_line(datadir .. "inbox_done.txt", id)
    end
  end
end

local function poll_deaths()
  local text = read_file(datadir .. "deaths.txt")
  if not text then return end
  for line in text:gmatch("[^\r\n]+") do
    local id, source = line:match("^([^|]+)|(.*)$")
    if id and not deaths_taken[id] then
      deaths_taken[id] = true
      pending_deaths = pending_deaths + 1
      notices[#notices + 1] = "DeathLink: " .. source
      append_line(datadir .. "deaths_done.txt", id)
    end
  end
end

local function poll_effects()
  local text = read_file(datadir .. "effects.txt")
  if not text then return end
  for line in text:gmatch("[^\r\n]+") do
    local id, kind, source = line:match("^([^|]+)|([^|]+)|(.*)$")
    if id and not effects_taken[id] then
      effects_taken[id] = true
      pending_effects[#pending_effects + 1] = {id = id, kind = kind, source = source}
    end
  end
end

local function event(kind, fields)
  local parts = {kind}
  for _, kv in ipairs(fields) do parts[#parts + 1] = kv[1] .. "=" .. tostring(kv[2]) end
  parts[#parts + 1] = "seed=" .. (session.seed or "")
  append_line(datadir .. "events.txt", table.concat(parts, " "))
end

-- ---------- game reads ----------

local function p1(off) return B[1] + off end
local function p2(off) return B[2] + off end
-- A profile can replace any of these with its own function (same name in the profile table),
-- for games whose state is not a single byte compare.
local function human()
  if prof.human then return prof.human() end
  return rb(p1(A.human)) == 1
end
local function in_match()
  if prof.in_match then return prof.in_match() end
  return rb(A.in_match) ~= 0
end
local function on_select()
  if prof.on_select then return prof.on_select() end
  return rb(A.select_flag) == 0x02
end
local function cursor_char() return rb(p1(A.character)) end

local function bcd_to_num(v) return math.floor(v / 16) * 10 + v % 16 end

-- Keep the select screen from auto-picking the hovered (locked) character.
local function hold_select_timer()
  if prof.hold_select_timer then return prof.hold_select_timer() end
  if bcd_to_num(rb(A.select_timer)) < bcd_to_num(prof.select_timer_hold) then
    wb(A.select_timer, prof.select_timer_hold)
  end
end

-- Meter of player n (1 = you, 2 = the CPU); profiles with an odd meter give hooks taking the player base
local function read_meter(n)
  local addr = B[n or 1] + A.meter
  if prof.meter_word then return rw(addr) end
  return rb(addr)
end
local function write_meter(v, n)
  local addr = B[n or 1] + A.meter
  if prof.meter_word then ww(addr, v) else wb(addr, v) end
end
local function drain_meter(n)
  if prof.drain_meter then return prof.drain_meter(B[n or 1]) end
  write_meter(0, n)
end
local function fill_meter()
  if prof.fill_meter then return prof.fill_meter(B[1]) end
  if read_meter() < prof.meter_full then write_meter(prof.meter_full) end
end
local function has_meter(n)
  if prof.has_meter then return prof.has_meter(B[n]) end
  return read_meter(n) > 0
end
local function meter_full(n)
  if prof.meter_maxed then return prof.meter_maxed(B[n]) end
  return read_meter(n) >= prof.meter_full - 1
end
local function alive(life) return life > 1 and life < 0x8000 end

-- Boosts are held until they help; traps go right away
local function effect_ready(kind, super_ok)
  if kind == "heal" then return rw(p1(A.life)) <= prof.full_life - math.floor(prof.full_life * 3 / 10)
  elseif kind == "charge" then return super_ok and not meter_full(1) -- a locked super caps it anyway
  elseif kind == "cpu_drain" then return has_meter(2)
  elseif kind == "cpu_hit" then return alive(rw(p2(A.life)))
  end
  return true
end

-- ---------- public ----------

function M.init(profile, dir)
  prof, A, B = profile, profile.addr, profile.addr.player_base
  datadir = dir
  ensure_dir(datadir)
  local done = read_file(datadir .. "inbox_done.txt")
  if done then for id in done:gmatch("[^\r\n]+") do shown[id] = true end end
  local dead = read_file(datadir .. "deaths_done.txt")
  if dead then for id in dead:gmatch("[^\r\n]+") do deaths_taken[id] = true end end
  local applied = read_file(datadir .. "effects_done.txt")
  if applied then for id in applied:gmatch("[^\r\n]+") do effects_taken[id] = true end end
  poll_session()
end

function M.active() return session ~= nil end
function M.in_match() return in_match() end
-- For tests: effect timers and meter.
function M.state()
  return {notice = notice_left > 0 and current_notice or nil, notice_left = notice_left, queued = #notices,
    jam = jam_until > frame and jam_button or nil, reverse = reverse_until > frame, pending = #pending_effects,
    meter = (prof.addr.meter and read_meter()) or nil, pending_kinds = (function()
      local k = {}; for _, e in ipairs(pending_effects) do k[#k + 1] = e.kind end; return table.concat(k, ",") end)()}
end

-- Call once per frame before emulation, with any extra inputs to apply (may be nil).
function M.before(extra)
  local t = {}
  if extra then for k, v in pairs(extra) do t[k] = v end end
  if session then
    t["P2 Start"] = false -- single-player arcade from the P1 side only
    if human() then
      if in_match() then
        for _, b in ipairs(prof.buttons) do
          if not unlocked_buttons[b.id] then t[b.input:format(1)] = false end
        end
        if jam_button and frame < jam_until then t[jam_button] = false end
        if frame < reverse_until then
          -- swap the player's left and right (held keys come from joypad.get, test inputs from extra)
          local pad = joypad.get() or {}
          local left = (extra and extra["P1 Left"]) or pad["P1 Left"]
          local right = (extra and extra["P1 Right"]) or pad["P1 Right"]
          t["P1 Left"], t["P1 Right"] = right and true or false, left and true or false
        end
      elseif on_select() and not unlocked_chars[cursor_char()] then
        for _, b in ipairs(prof.buttons) do t[b.input:format(1)] = false end
        hold_select_timer()
      end
    end
  end
  joypad.set(t)
end

-- Call once per frame after emulation.
function M.after()
  frame = frame + 1
  if frame % POLL_FRAMES == 1 then poll_session(); if session then poll_inbox(); poll_deaths(); poll_effects() end end
  fighting = in_match()
  select_locked = session ~= nil and human() and on_select() and not unlocked_chars[cursor_char()]
    and cursor_char() or false
  if not session then prev = {}; return end

  local is_human = human()
  local super_ok = super_unlocked or (super_chars ~= nil and super_chars[rb(p1(A.character))])
  if is_human and in_match() and not super_ok then
    if prof.cap_meter then
      prof.cap_meter()
    else
      local cap = prof.meter_full - 1
      if read_meter() > cap then write_meter(cap) end
    end
  end

  -- DeathLink received: P1 down to 1 health once a round is live (a hit then costs the round)
  if pending_deaths > 0 and is_human and in_match() then
    local life = rw(p1(A.life))
    if life > 1 and life < 0x8000 then
      ww(p1(A.life), 1)
      if prof.life_backup then ww(p1(A.life) + prof.life_backup, 1) end
      pending_deaths = pending_deaths - 1
      death_this_fight = true
    end
  end

  -- Traps and gift boosts: one at a time, in a live round with P1 alive
  if effect_wait > 0 then effect_wait = effect_wait - 1 end
  if #pending_effects > 0 and effect_wait == 0 and is_human and in_match() then
    local life = rw(p1(A.life))
    local pick
    for i, e in ipairs(pending_effects) do if effect_ready(e.kind, super_ok) then pick = i; break end end
    if alive(life) and pick then
      local e = table.remove(pending_effects, pick)
      local full = prof.full_life
      local text = EFFECT_NAMES[e.kind] or e.kind
      if e.kind == "hit" then
        ww(p1(A.life), math.max(1, life - math.floor(full / 10)))
      elseif e.kind == "heal" then
        local new = math.min(full, life + math.floor(full * 3 / 10))
        ww(p1(A.life), new)
        if prof.life_backup and rw(p1(A.life) + prof.life_backup) < new then ww(p1(A.life) + prof.life_backup, new) end
      elseif e.kind == "drain" then
        drain_meter()
      elseif e.kind == "charge" then
        fill_meter()
      elseif e.kind == "cpu_drain" then
        drain_meter(2)
      elseif e.kind == "cpu_hit" then
        local cpu = rw(p2(A.life))
        local new = math.max(1, cpu - math.floor(full * 15 / 100))
        ww(p2(A.life), new)
        if prof.life_backup and rw(p2(A.life) + prof.life_backup) > new then ww(p2(A.life) + prof.life_backup, new) end
      elseif e.kind == "jam" then
        local open = {}
        for _, b in ipairs(prof.buttons) do if unlocked_buttons[b.id] then open[#open + 1] = b end end
        if #open > 0 then
          local b = open[math.random(#open)]
          jam_button, jam_until = b.input:format(1), frame + JAM_FRAMES
          text = text .. " (" .. b.id .. ")"
        end
      elseif e.kind == "reverse" then
        reverse_until = frame + REVERSE_FRAMES
      end
      notices[#notices + 1] = text .. ": " .. e.source
      append_line(datadir .. "effects_done.txt", e.id)
      effect_wait = EFFECT_GAP
    end
  end

  local cur = {
    fight = rb(A.fight_index) + 1,
    char = rb(p1(A.character)), opp = rb(p2(A.character)),
    ending = prof.clear_state ~= nil and rb(prof.clear_state.addr) == prof.clear_state.value,
    playing = A.playing and rb(p1(A.playing)) or nil,
  }
  if A.round_wins then
    cur.w1, cur.w2 = rb(p1(A.round_wins)), rb(p2(A.round_wins))
    cur.round = rb(A.round_no) + 1
  end
  if is_human and prev.fight then
    if prof.fight_by_index then
      -- No usable round counter (Vampire Savior): a fight is won when the game moves on to the
      -- next one (a loss keeps the same index for the continue); the last one when the ending starts.
      if cur.fight == prev.fight + 1 then
        event("fight", {{"n", prev.fight}, {"char", prev.char}, {"opp", prev.opp}})
        event("success", {{"why", "fight_won"}})
      end
      if cur.ending and not prev.ending then
        event("fight", {{"n", cur.fight}, {"char", cur.char}, {"opp", cur.opp}})
      end
    elseif cur.w1 > prev.w1 then
      local perfect = rw(p1(A.life)) == prof.full_life and 1 or 0
      event("round", {{"fight", cur.fight}, {"round", cur.round}, {"char", cur.char}, {"opp", cur.opp},
        {"perfect", perfect}})
      if perfect == 1 then event("success", {{"why", "perfect"}}) end
      if cur.w1 == prof.rounds_to_win then
        event("fight", {{"n", cur.fight}, {"char", cur.char}, {"opp", cur.opp}})
        if not prof.clear_state and cur.fight >= prof.arcade_fights then event("clear", {{"char", cur.char}}) end
      end
    end
    -- Games with hidden extra fights (Alpha 2's Akuma) clear when the ending starts instead.
    if cur.ending and not prev.ending then event("clear", {{"char", cur.char}}) end
    -- Fight lost: P2 took the rounds it needs, or (games without a round counter) P1's
    -- "playing" flag dropped outside the ending
    local lost = (cur.w2 and cur.w2 > prev.w2 and cur.w2 == prof.rounds_to_win)
      or (cur.playing and prev.playing and prev.playing ~= 0 and cur.playing == 0 and not cur.ending and in_match())
    if cur.w2 and cur.w2 > prev.w2 then event("setback", {{"why", "round_lost"}}) end
    if lost and prof.fight_by_index then event("setback", {{"why", "fight_lost"}}) end
    if lost then
      event("lost", {{"n", cur.fight}, {"char", cur.char}, {"opp", cur.opp}, {"dl", death_this_fight and 1 or 0}})
      death_this_fight = false
    end
  end
  if cur.fight ~= prev.fight then death_this_fight = false end
  prev = cur
end

-- Call from gui.register.
function M.draw()
  -- Fightcade's FBNeo keeps the last drawing on screen while a script draws nothing, so a notice that has
  -- run out would stay up for the whole fight: clear it every frame before drawing.
  if gui.clearuncommitted then gui.clearuncommitted() end
  if notice_left <= 0 and #notices > 0 then
    current_notice = table.remove(notices, 1); notice_left = NOTICE_FRAMES
  end
  if notice_left > 0 then
    notice_left = notice_left - 1
    local w = #current_notice * 4 + 8
    local x = math.max(0, math.floor((384 - w) / 2))
    gui.box(x, 196, x + w, 208, 0x000000C0, 0xFFFFFFFF)
    gui.text(x + 4, 199, current_notice, 0xFFFF80FF)
  end
  if not fighting then gui.text(4, 4, status, session and 0x80FF80FF or 0xC0C0C0FF) end
  if select_locked then
    local name = prof.characters[select_locked] or "This character"
    gui.text(150, 100, name .. " is locked", 0xFF6060FF)
  end
end

-- Paths and loading helpers for entry scripts.
function M.default_datadir(rom)
  local base = os.getenv("FBNEO_AP_DATA")
  if base and base ~= "" then return base:gsub("[\\/]?$", "\\") end
  return (os.getenv("APPDATA") or ".") .. "\\FBNeo-AP\\" .. rom .. "\\"
end

return M
