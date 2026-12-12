-- Scan settings for Vampire Savior (vsav). Starting points from the community training-mode notes.
-- Character ids (P1 byte 0xFF8782, follows the select cursor), checked on screen:
-- 00 B.B. Hood, 01 Demitri, 02 J.Talbain, 03 Victor, 04 L.Raptor, 05 Morrigan, 06 Anakaris,
-- 08 Bishamon, 09 Rikuo, 0A Sasquatch, 0C Q-Bee, 0D Hsien-Ko, 0E Lilith, 0F Jedah; 07 Felicia (cand.)
return {
  p1 = 0xFF8400, p2 = 0xFF8800,
  life = 0x50, life_backup = 2,   -- word; red health right after
  timer = 0xFF8109, timer_size = 1, timer_start = 0x63, -- 99, not BCD
  coin_frames = {900, 940, 980, 1020, 1060, 1100}, -- 2 coins per credit in this set
  life_max = 288,
  -- Finish rounds with a real hit (default): a time-over ends the whole match here, and health 0
  -- without a hit doesn't end the round.
  winners = {1, 2, 1, 1, 1, 1, 1, 1, 1, 1}, -- fight 2 lost once (continue), then on to the end
  log_changes = {0xFF87B0, 0xFF8605}, -- loss candidates
  stop_frame = 30000,
  select_timer = 0xFF8426, -- byte [ok] 30 -> 0 once a second on select, then 10 -> 0 for speed select
  watch = {{name = "meter 850A", addr = 0xFF850A}, {name = "stocks 8509", addr = 0xFF8509},
    {name = "fight 8115", addr = 0xFF8115}},
  state = 0xFF8005,  -- 02 select, 04 fight (same engine as Alpha 2)
  idle_seconds = 60, snap_every = 60, select_delay = 30,
  char = 0xFF8782,   -- P1 character byte (follows the select cursor)
  walk_step = 48,
  walk = {"P1 Down", "P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Down", "P1 Right", "P1 Right", "P1 Right", "P1 Right", "P1 Down", "P1 Right", "P1 Right", "P1 Right"},
}
