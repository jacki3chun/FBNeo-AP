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
--                   lost   n=<n> char=<id> opp=<id>        (arcade fight n lost)
--   inbox.txt       written by the client: notices to show, "<id>|<text>" per line.
--   inbox_done.txt  appended here: ids of notices already shown.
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

local function read_meter()
  if prof.meter_word then return rw(p1(A.meter)) end
  return rb(p1(A.meter))
end
local function write_meter(v)
  if prof.meter_word then ww(p1(A.meter), v) else wb(p1(A.meter), v) end
end

-- ---------- public ----------

function M.init(profile, dir)
  prof, A, B = profile, profile.addr, profile.addr.player_base
  datadir = dir
  ensure_dir(datadir)
  local done = read_file(datadir .. "inbox_done.txt")
  if done then for id in done:gmatch("[^\r\n]+") do shown[id] = true end end
  poll_session()
end

function M.active() return session ~= nil end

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
  if frame % POLL_FRAMES == 1 then poll_session(); if session then poll_inbox() end end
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

  local cur = {
    fight = rb(A.fight_index) + 1,
    char = rb(p1(A.character)), opp = rb(p2(A.character)),
    ending = prof.clear_state ~= nil and rb(prof.clear_state.addr) == prof.clear_state.value,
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
      end
      if cur.ending and not prev.ending then
        event("fight", {{"n", cur.fight}, {"char", cur.char}, {"opp", cur.opp}})
      end
    elseif cur.w1 > prev.w1 then
      local perfect = rw(p1(A.life)) == prof.full_life and 1 or 0
      event("round", {{"fight", cur.fight}, {"round", cur.round}, {"char", cur.char}, {"opp", cur.opp},
        {"perfect", perfect}})
      if cur.w1 == prof.rounds_to_win then
        event("fight", {{"n", cur.fight}, {"char", cur.char}, {"opp", cur.opp}})
        if not prof.clear_state and cur.fight >= prof.arcade_fights then event("clear", {{"char", cur.char}}) end
      end
    end
    -- Games with hidden extra fights (Alpha 2's Akuma) clear when the ending starts instead.
    if cur.ending and not prev.ending then event("clear", {{"char", cur.char}}) end
    if cur.w2 and cur.w2 > prev.w2 and cur.w2 == prof.rounds_to_win then
      event("lost", {{"n", cur.fight}, {"char", cur.char}, {"opp", cur.opp}})
    end
  end
  prev = cur
end

-- Call from gui.register.
function M.draw()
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
