# Roadmap

## SSF2T profile (step 2) — done
Verified by scripted tests (tools/test_ssf2t.lua): super fires at meter 48 and a cap at 47 blocks
it; meter resets to 0 every round; perfect = winner life still 144 at round end. Single-player
arcade only: P1 side (block P2 Start), continues need no special handling.
- Later, optional: Akuma (secret boss) in the ladder; fight picker by rewriting `ladder`.

## Bridge (step 3) — done
`lua/ap_bridge.lua` + `lua/ap/bridge.lua`, tested end to end by `tools/test_bridge.lua` (14/14):
character lock (+ select timer hold), P2 Start block, button locks, meter cap, live unlocks from
session.txt, events (round/perfect, fight n, clear, lost), inbox notices.
- Not yet seen on screen: the "<name> is locked" text and the notice box.

## SSF2T apworld (step 4) — first version done
`apworld/ssf2t` (build: `python tools/build_apworld.py` -> dist/ssf2t.apworld, ships the Lua bridge).
Generated a 2-player seed (free_pick + per_character) and ran it end to end: server + client +
game through the bridge (tools/test_e2e.lua): events became checks, received items updated
session.txt live, notices showed in game.
- Later: update check (as in 3SX-AP), DeathLink (bridge already writes `lost`), filler with an
  effect, Universal Tracker support.

## Street Fighter Alpha 2 (sfa2) — first version done
Profile `lua/profiles/sfa2.lua`, apworld `apworld/sfa2` (copy of ssf2t with Alpha 2 ids: 18 characters,
8 arcade fights, two perfect tiers). Bridge test `tools/test_sfa2.lua` 8/8: character lock incl. the
hidden select auto-pick (held via 0xFFB1B2), live unlock, meter cap (level 1 of 3; tested that a capped
meter blocks the super), round/fight/clear events. Seed generates.
- Bridge now takes per-game overrides (human/in_match/on_select/hold_select_timer functions, word
  meter, clear_state). Alpha 2 clears on the ending, since Akuma's hidden fight shares fight index 7.
- e2e with the real client passed. Not done: a played session.
- Effort: about one session; the scanner tools (scan/charwalk/selidle/probe) did most of it.

## Vampire Savior (vsav) — first version done
Fight checks only (no rounds: two health bars per fighter in one fight). 15 characters, 7 fights
(Jedah or a rival last), clear on the ending. Bridge mode `fight_by_index`: a fight is won when the
fight index moves on. Super lock = Special Stock (stocks held at 0, meter below one stock).
e2e passed; select hold passed. Not tested: that a capped meter blocks EX/ES moves.

## Client
- Tracker beside the log (apworld/common/gui.py, every game): buttons, super, characters, fights.
- Launch game button / `/launch`: copies the scripts to `<Fightcade>\emulator\fbneo\fbneoap\` and
  starts FBNeo with a relative script path (FBNeo reads "-x" inside its arguments as options).
  Tested by the user from the Archipelago Launcher.

## DeathLink — done
Option `death_link` in every game. Sends on a lost arcade fight (round wins, or the profile's `playing`
flag); a received death sets P1 (and red) health to 1 in the next live round. Scripted test passes in all
three games; two-client test not run yet.

## Traps, gifts and TrapLink — done (v0.2)
Shared by every game (apworld/common/traps.py, bridge effects.txt): Hit Trap, Meter Drain, Button Jam, Reversed
Controls; heal and meter boosts from gifts. Options as in 3SX-AP: trap_percentage, trap_weights, send_traps,
send_traps_traplink, receive_traps, trap_link, gifting. TrapLink in and out capped at 6 a minute.
- Later, per game: Stun, CPU Rage, Taunt (need game addresses).

## Rewards — done (v0.3)
Filler items are rewards (apworld/common/traps.py `REWARDS`, option `reward_weights`): Health Boost, Meter Boost,
CPU Hit, CPU Meter Drain; Training Session kept at weight 0. The bridge holds a boost until it helps.
- More ideas: Guard Up (half damage 20 s), Power Up (CPU takes +50% 20 s), Time Extension, Second Wind.

## Special move locks — spike done (SSF2T, 2026-12-13)
Found in P1's player block (tools/ramscan/spike_specials.lua + specials.py, Ryu vs an idle P2 in versus):
- `+0x003` action state: 0x00 standing, 0x02 moving, 0x0A normal attack, **0x0C special move**.
- `+0x088` (mirror `+0x16A`) which special: Ryu 0 Hadoken, 2 Tatsumaki, 4 Shoryuken (move number x 2).
- `+0x090..0x0A1` the motion-input trackers (advance as the motion is input).
Block (tools/ramscan/spike_block_special.lua): when `+0x003` becomes 0x0C with a locked `+0x088`, write
`+0x003 = 0`. Locked Hadoken x3: no fireball, no damage, Ryu back to standing with no visual glitch;
unlocked Hadoken hit (-19) and Shoryuken still came out.
- Next: the move ids of every character (scripted per character, versus vs an idle P2; charge moves need
  charge inputs), then the same search in Alpha 2 and Vampire Savior.

## Next steps
- First release: one zip with every game's apworld.
- Played sessions for Alpha 2 and Vampire Savior.
- Generic profile verifier: turn tools/test_bridge.lua into one script that runs these checks
  for any profile, so a new game is "fill in the profile, run the verifier".
- Step 6: Alpha 3.
