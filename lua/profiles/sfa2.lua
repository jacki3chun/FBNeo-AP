-- Profile: Street Fighter Alpha 2 (Euro 960229), FBNeo rom "sfa2" (CPS2, 68000).
-- Addresses found with tools/ramscan (Dec 2026): scan.lua runs (scripted wins/losses, a full arcade
-- run to the ending), charwalk.lua (roster ids on screen), selidle.lua and probe_sfa2.lua.
-- Status: [ok] seen behaving as described in those runs; [cand] candidate, not verified.
-- Arcade is 8 fights. Akuma can cut in as a hidden fight before the final boss with the same fight
-- index, so the clear comes from the ending starting, not from a fight count.
local P1, P2 = 0xFF8400, 0xFF8800
local rb, wb = memory.readbyte, memory.writebyte

local MODE = 0xFF8001      -- byte [ok] 0x02 in a real game (select, fights, ending); 0x18 in the
                           --   attract demo fights
local STATE = 0xFF8005     -- byte [ok] within a real game: 0x02 select, 0x04 fight, 0x0A ending.
                           --   Means other things in attract mode, so always read it with MODE
local TIMER = 0xFF8109     -- byte [ok] round clock, 99 (0x63, not BCD) at round start
local SELECT_TIMER = 0xFFB1B2 -- byte [ok] select countdown, 0x0F at the start, one step about every
                              --   4 s; the hovered character is picked when it runs out. Holding it
                              --   kept the select screen open past the usual 33 s
local SELECT_HOLD = 0x04

local function real_game() return rb(MODE) == 0x02 end

return {
  rom = "sfa2",
  name = "Street Fighter Alpha 2",

  buttons = {
    {id = "LP", input = "P%d Weak Punch"},   {id = "MP", input = "P%d Medium Punch"},
    {id = "HP", input = "P%d Strong Punch"}, {id = "LK", input = "P%d Weak Kick"},
    {id = "MK", input = "P%d Medium Kick"},  {id = "HK", input = "P%d Strong Kick"},
  },
  directions = {"P%d Up", "P%d Down", "P%d Left", "P%d Right"},

  -- [ok] all 18 checked on the select screen (tools/ramscan/charwalk.lua)
  characters = {
    [0x00] = "Ryu",     [0x01] = "Ken",      [0x02] = "Akuma",   [0x03] = "Charlie",
    [0x04] = "Chun-Li", [0x05] = "Adon",     [0x06] = "Sodom",   [0x07] = "Guy",
    [0x08] = "Birdie",  [0x09] = "Rose",     [0x0A] = "M.Bison", [0x0B] = "Sagat",
    [0x0C] = "Dan",     [0x0D] = "Sakura",   [0x0E] = "Rolento", [0x0F] = "Dhalsim",
    [0x10] = "Zangief", [0x11] = "Gen",
  },

  arcade_fights = 8,    -- [ok] fight index 0..7; the final boss depends on the character
  rounds_to_win = 2,
  full_life = 144,      -- [ok]
  life_backup = 2,      -- red (recoverable) health right after life; DeathLink sets both
  meter_full = 48,      -- [ok] level 1 of 3 (meter 0..144). Capped at 47 a super motion does
                        --   nothing; at 144 it fires and uses 48 (probe_sfa2.lua). Custom combos
                        --   also need level 1, so the same lock covers them
  meter_word = true,    -- the meter is a word

  -- Clear = the ending starts in a real game (see the note at the top)
  clear_state = {addr = STATE, value = 0x0A},

  human = real_game,
  in_match = function() return real_game() and rb(STATE) == 0x04 end,
  on_select = function() return real_game() and rb(STATE) == 0x02 end,
  hold_select_timer = function()
    if rb(SELECT_TIMER) < SELECT_HOLD then wb(SELECT_TIMER, SELECT_HOLD) end
  end,

  addr = {
    player_base = {P1, P2},
    life       = 0x50,  -- word [ok] 144 at round start; negative after a KO
    meter      = 0x9E,  -- word [ok] 0..144 (3 levels of 48); resets each fight
    round_wins = 0xA6,  -- byte [ok] rounds won in the current fight (P1 0xFF84A6, P2 0xFF88A6)
    character  = 0x82,  -- byte [ok] character id; on select it follows the cursor
    round_no    = 0xFF8103, -- byte [ok] 0-based round in the current fight
    fight_index = 0xFF8115, -- byte [ok] 0-based arcade fight (Akuma's hidden fight shares 7)
    round_timer = TIMER,
  },
}
