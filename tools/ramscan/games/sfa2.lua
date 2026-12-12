-- Scan settings for Street Fighter Alpha 2 (sfa2). Starting points from the community training-mode notes.
-- Character ids (P1 byte 0xFF8482, follows the select cursor), all 18 checked on screen:
-- 00 Ryu, 01 Ken, 02 Akuma, 03 Charlie, 04 Chun-Li, 05 Adon, 06 Sodom, 07 Guy, 08 Birdie,
-- 09 Rose, 0A M. Bison, 0B Sagat, 0C Dan, 0D Sakura, 0E Rolento, 0F Dhalsim, 10 Zangief, 11 Gen
return {
  p1 = 0xFF8400, p2 = 0xFF8800,
  life = 0x50, life_backup = 2, life_max = 144,
  timer = 0xFF8109, timer_size = 1, timer_start = 0x63, -- 99, not BCD (training notes write 99)
  coin_frames = {900, 940, 980, 1020, 1060, 1100},     -- in case this set needs 2 coins per credit
  -- winners: default all P1, to play arcade through to the end
  stop_frame = 7000,
  attract_frame = 800,
  -- Select-timer test: the auto-pick seems frame based (word counts up 60/s from select start)
  select_hold = {addr = 0xFFB1B2, value = 0x0F, size = 1, seconds = 45, after = 40},
  watch = {{name = "meter 849E", addr = 0xFF849E}, {name = "meter 849F", addr = 0xFF849F},
    {name = "fight 8115", addr = 0xFF8115}},
  char = 0xFF8482,   -- P1 character byte (follows the select cursor)
  walk_step = 60,
  state = 0xFF8005,  -- game state: 02 select, 04 fight
  idle_seconds = 45,
  walk = {"P1 Up", "P1 Right", "P1 Right", "P1 Right", "P1 Left", "P1 Left", "P1 Left"},
}
