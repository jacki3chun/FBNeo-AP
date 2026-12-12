# Testing

What every game must pass before it's marked as supported, and a record of the tests run so far.
Tests run in Fightcade's FBNeo (`fcadefbneo`) with Lua scripts under `tools/`; logs go to `tools/test_out/`
(not committed). Keep tests short.

## Checklist for a new game

Finding the addresses (tools/ramscan, see each game's `tools/ramscan/games/<rom>.lua`):

1. **Inputs**: button and direction names (`scan.lua` logs them).
2. **Roster**: every character id matched to its name on screen (`charwalk.lua`).
3. **Health, round timer, fight index**, and the round-win counter if the game has rounds (`scan.lua`
   with scripted wins and losses, then `find.py`).
4. **Real game vs attract demo**: a byte that tells a human game from the demo fights (snapshot a demo fight).
5. **Select screen**: the "on select" state and the select timer. Hold the timer and confirm the game does
   not auto-pick (`selidle.lua`, then a hold run).
6. **Meter**: the address and the level a super needs. Confirm a capped meter blocks the super.
7. **Arcade length and clear**: play arcade to the end (`scan.lua`, all wins) and note the fight count,
   hidden fights and how the ending shows in memory.
8. **Fight lost** (DeathLink sends on it): what marks a lost fight. With rounds, P2's round wins reaching
   the needed count; without, find a flag (`scan.lua` with `winners` including a 2 and `log_changes`).
   Also note any recoverable ("red") health next to life: a received death sets both (`life_backup`).

Bridge and AP tests (all required):

| Test | Script | What it proves |
|---|---|---|
| Bridge test | `tools/test_<rom>.lua` or `tools/test_bridge.lua` | locks, live unlocks, meter cap, events |
| **Locked cursor hold** | `tools/test_select_hold.lua` | idle 45 s on a locked character: no auto-pick |
| Seed generation | `ArchipelagoGenerate.exe` (free_pick + per_character YAMLs) | the world generates |
| End to end | `tools/test_e2e_<rom>.lua` + server + client | events become checks; items reach the game live |
| **DeathLink** | `tools/test_deathlink.lua` | a received death drops P1 to 1 health; the lost fight it causes is marked `dl=1` (not sent back) |
| DeathLink, both ways | two clients with `death_link: true` on one server | losing a fight kills the other slot, and the other way round |
| Tracker | open the client on a seed (free_pick and per_character) | buttons, super, characters, fights light up |
| Played session | the user plays | it feels right; nothing the scripts missed |

After any bridge change, rerun the bridge test, the hold test and the DeathLink test of **every** supported game.

## Results

### Super Street Fighter II Turbo (ssf2t)
| Date | Test | Result |
|---|---|---|
| 2026-12 | Address scans + verify_ssf2t.lua | all addresses confirmed |
| 2026-12-12 | test_bridge.lua | 14/14 (rerun after each bridge change) |
| 2026-12 | Seed generation | ok |
| 2026-12 | End to end (test_e2e.lua) | ok: checks sent, items live, notices |
| 2026-12-12 | Locked cursor hold (test_select_hold.lua) | PASS: still on select after 45 s |
| 2026-12-12 | Tracker in the client | ok (screenshots of the connected client) |
| | Played session | user played a few fights |
| | Client Launch game / `/launch` | same code as vsav (tested there); not run for this game |

### Street Fighter Alpha 2 (sfa2)
| Date | Test | Result |
|---|---|---|
| 2026-12-12 | Address scans, full arcade run (8 fights, hidden Akuma fight, ending) | done |
| 2026-12-12 | probe_sfa2.lua: super fires at full meter, blocked at 47 | ok |
| 2026-12-12 | test_sfa2.lua | 8/8 (incl. no auto-pick after 45 s on locked Ryu) |
| 2026-12-12 | Seed generation | ok |
| 2026-12-12 | End to end (test_e2e_sfa2.lua) | ok: fight 1 + fight 8 + clear checks, items live |
| 2026-12-12 | Locked cursor hold (test_select_hold.lua) | PASS: still on select after 45 s |
| 2026-12-12 | Tracker in the client | ok (screenshots of the connected client) , per_character layout ok |
| | Played session | not yet |

### Vampire Savior (vsav)
| Date | Test | Result |
|---|---|---|
| 2026-12-12 | Address scans, roster walk, full arcade runs (7 fights, Jedah, ending) | done |
| 2026-12-12 | Select timer hold (scan.lua, 45 s) | ok |
| 2026-12-12 | Seed generation | ok |
| 2026-12-12 | End to end (test_e2e_vsav.lua) | ok: lock, fight 1 + clear checks, items live |
| 2026-12-12 | Locked cursor hold (test_select_hold.lua) | PASS: still on select after 45 s |
| | Meter cap blocks EX/ES moves | not tested (stocks held at 0) |
| 2026-12-12 | Tracker in the client | ok (screenshots of the connected client) |
| 2026-12-12 | Client Launch game button (user, from the Archipelago Launcher) | ok after fix: scripts now go to emulator\fbneo\fbneoap and are passed as a relative path (FBNeo read "-AP" in %APPDATA%\FBNeo-AP as an option) |
| | Played session | not yet |

### DeathLink (2026-12-12, test_deathlink.lua)
| Game | Death received (P1 to 1 health) | Lost event dl=1 (no bounce) |
|---|---|---|
| ssf2t | PASS | PASS |
| sfa2 | PASS (red health 1 too) | PASS |
| vsav | PASS (red health 1 too) | PASS (loss flag 0xFF87B0) |

After the DeathLink bridge changes: ssf2t test_bridge 14/14, test_sfa2 8/8; seed with all three games and
`death_link: true` generates (slot data has it). Hold test: ssf2t PASS, vsav PASS (a first vsav run failed
only because the cursor was moved by hand), sfa2 cut off by the run's time limit (its select hold is also
covered by test_sfa2). Not run yet: DeathLink both ways with two clients.
