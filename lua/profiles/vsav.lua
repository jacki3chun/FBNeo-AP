-- Profile: Vampire Savior (Euro 970519), FBNeo rom "vsav" (CPS2, 68000). Same engine as Alpha 2.
-- Addresses found with tools/ramscan (Dec 2026): scan.lua runs (KO by a real hit, two full arcade
-- runs), charwalk.lua (roster ids on screen) and selidle.lua. Meter from the community training-mode
-- notes. Status: [ok] seen behaving as described; [cand] candidate, not verified.
-- No usable rounds: each player has two health bars that refill mid-fight, so this game only has
-- fight checks. A fight is won when the fight index moves on (a loss keeps it for the continue);
-- the last fight and the clear come from the ending.
local P1, P2 = 0xFF8400, 0xFF8800
local rb, rw, wb, ww = memory.readbyte, memory.readword, memory.writebyte, memory.writeword

local MODE = 0xFF8001      -- byte [ok] 0x02 in a real game (select, fights, ending) [cand: demo value]
local STATE = 0xFF8005     -- byte [ok] within a real game: 0x02 select, 0x04 fight, 0x0A ending/credits
local SELECT_TIMER = P1 + 0x26 -- byte [ok] 30 -> 0 once a second on select, then 10 -> 0 for the
                               --   Normal/Turbo choice; at 0 the hovered character is picked.
                               --   Held at 30 it kept the select screen open for 45 s
local SELECT_HOLD = 4
local METER, STOCKS = 0x10A, 0x109 -- from a player base: word meter (0x90 = one stock), byte stocks [ok]

local function real_game() return rb(MODE) == 0x02 end

return {
  rom = "vsav",
  name = "Vampire Savior",

  buttons = {
    {id = "LP", input = "P%d Weak Punch"},   {id = "MP", input = "P%d Medium Punch"},
    {id = "HP", input = "P%d Strong Punch"}, {id = "LK", input = "P%d Weak Kick"},
    {id = "MK", input = "P%d Medium Kick"},  {id = "HK", input = "P%d Strong Kick"},
  },
  directions = {"P%d Up", "P%d Down", "P%d Left", "P%d Right"},

  -- [ok] all 15 checked on the select screen (0x0B is not used)
  characters = {
    [0x00] = "B.B. Hood", [0x01] = "Demitri",  [0x02] = "Jon Talbain", [0x03] = "Victor",
    [0x04] = "Lord Raptor", [0x05] = "Morrigan", [0x06] = "Anakaris",  [0x07] = "Felicia",
    [0x08] = "Bishamon",  [0x09] = "Rikuo",    [0x0A] = "Sasquatch",   [0x0C] = "Q-Bee",
    [0x0D] = "Hsien-Ko",  [0x0E] = "Lilith",   [0x0F] = "Jedah",
  },

  arcade_fights = 7,     -- [ok] fight index 0..6; the last opponent depends on the character
  fight_by_index = true, -- fight checks from the fight index (no round counter)
  full_life = 288,
  life_backup = 2,      -- red (recoverable) health right after life; DeathLink sets both
  clear_state = {addr = STATE, value = 0x0A},

  human = real_game,
  in_match = function() return real_game() and rb(STATE) == 0x04 end,
  on_select = function() return real_game() and rb(STATE) == 0x02 end,
  hold_select_timer = function()
    if rb(SELECT_TIMER) < SELECT_HOLD then wb(SELECT_TIMER, SELECT_HOLD) end
  end,
  -- Super lock: EX specials and ES moves need a stock, so keep stocks at 0 and the meter short of one.
  -- Meter hooks take the player base (P1 you, P2 the CPU)
  drain_meter = function(p) wb(p + STOCKS, 0); ww(p + METER, 0) end,
  fill_meter = function(p) if rb(p + STOCKS) < 5 then wb(p + STOCKS, rb(p + STOCKS) + 1) end end, -- one more stock
  has_meter = function(p) return rb(p + STOCKS) > 0 or rw(p + METER) > 0 end,
  meter_maxed = function(p) return rb(p + STOCKS) >= 5 end,
  cap_meter = function()
    if rb(P1 + STOCKS) > 0 then wb(P1 + STOCKS, 0) end
    if rw(P1 + METER) > 0x8F then ww(P1 + METER, 0x8F) end
  end,

  addr = {
    player_base = {P1, P2},
    life        = 0x50,     -- word [ok] 288 full; negative after a KO
    playing     = 0x3B0,    -- [ok] 01 in a fight, 00 the moment P1 loses (DeathLink sends on it)
    character   = 0x382,    -- byte [ok] P1 0xFF8782 follows the select cursor; P2 0xFF8B82 opponent
    fight_index = 0xFF8115, -- byte [ok] 0-based arcade fight
  },
}
