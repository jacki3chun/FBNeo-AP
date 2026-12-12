-- Profile: Super Street Fighter II Turbo (World 940223), FBNeo rom "ssf2t" (CPS2, 68000).
-- Addresses found with tools/ramscan (Dec 2026); player-struct layout cross-checked
-- against the community training-mode notes for ssf2xjr1 (same 940223 program).
-- Status: [ok] seen behaving as described in scan/verify runs; [cand] candidate, not verified.
-- Character lock verified: forcing the 6 buttons released while the cursor is on a locked
-- character blocks the pick (tools/verify_ssf2t.lua).
local P1, P2 = 0xFF844E, 0xFF884E

return {
  rom = "ssf2t",
  name = "Super Street Fighter II Turbo",

  -- Driver input names (from joypad.get()); %d = player number.
  buttons = {
    {id = "LP", input = "P%d Weak Punch"},   {id = "MP", input = "P%d Medium Punch"},
    {id = "HP", input = "P%d Strong Punch"}, {id = "LK", input = "P%d Weak Kick"},
    {id = "MK", input = "P%d Medium Kick"},  {id = "HK", input = "P%d Strong Kick"},
  },
  directions = {"P%d Up", "P%d Down", "P%d Left", "P%d Right"},

  -- Character ids as stored in the game ([ok], select cursor order confirmed for 0,1,2,6).
  characters = {
    [0x00] = "Ryu",     [0x01] = "E.Honda", [0x02] = "Blanka",  [0x03] = "Guile",
    [0x04] = "Ken",     [0x05] = "Chun-Li", [0x06] = "Zangief", [0x07] = "Dhalsim",
    [0x08] = "M.Bison", [0x09] = "Sagat",   [0x0A] = "Balrog",  [0x0B] = "Vega",
    [0x0C] = "Cammy",   [0x0D] = "T.Hawk",  [0x0E] = "Fei Long", [0x0F] = "Dee Jay",
  },

  arcade_fights = 12,   -- [ok] ladder holds 12 opponents, last four are the bosses
  final_boss = 0x08,    -- M.Bison, always fight 12
  rounds_to_win = 2,    -- default arcade setting
  full_life = 144,      -- perfect round: the winner's life is still this at round end
  meter_full = 48,      -- [ok] super ready at 48; the bridge caps at meter_full - 1
  select_timer_hold = 0x05, -- BCD; held here while the cursor is on a locked character

  addr = {
    player_base = {P1, P2},
    -- Per player, offsets from player_base:
    life       = 0x2A,  -- word [ok], 144 at round start; a KO leaves it negative (0xFFFF)
    meter      = 0x2B4, -- byte [ok] super meter, 48 = full; capping it at 47 each frame blocks
                        --   supers (tested). Resets to 0 every round.
    round_wins = 0x390, -- byte [ok] rounds won in the current fight
    character  = 0x391, -- byte [ok] character id; on the select screen it follows the cursor
    human      = 0x38E, -- byte [ok] 1 from pressing Start; 0 in attract demo and after
                        --   losing a fight (continue screen); back to 1 on continue/new game.
                        --   Demo fights run with it at 0, so only count checks when it is 1

    round_phase = 0xFF8008, -- word [ok] 2..A intro, A fighting, C round over,
                            --   E->10 next round, E/C->12 fight over; 0 between fights
    in_match    = 0xFF847F, -- byte [ok] nonzero while a round is live
    round_no    = 0xFF8D51, -- byte [ok] 0-based round in the current fight
    round_timer = 0xFF8DCE, -- byte [ok] round clock (BCD, 0x99 at start)
    fight_index = 0xFF8C51, -- byte [ok] 0-based arcade fight, +1 when a fight is won
    ladder      = 0xFFE397, -- bytes [ok] opponent ids, every 2nd byte, 0x20 = end. First 8 are
                            --   random each game; then Balrog, Vega, Sagat, M.Bison
    select_flag = 0xFFE1CE, -- byte [ok] 0x02 cursor free on select, 0x04/0x06 pick animation,
                            --   0x00 otherwise
    select_timer = 0xFFE1D2, -- byte [ok] BCD seconds left on select (0x25 at first select);
                             --   at 0 the hovered character is picked, so hold it up while
                             --   the cursor is on a locked character
  },
}
