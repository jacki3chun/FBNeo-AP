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
9. **Traps and boosts** (`tools/test_effects.lua` checks them): health and meter must be writable mid-fight.
   If the game has more than one meter value (stocks, levels), give the profile `drain_meter` and `fill_meter`
   hooks (Vampire Savior: stocks + meter). Note anything that undoes a write (red health, a meter recount).
   The CPU's life and meter must be writable too (rewards): the meter hooks take the player base, and
   `has_meter` / `meter_maxed` hooks tell the bridge when a reward is useful if the meter isn't one value.
10. **Wire the apworld to the shared pieces** (copy from an existing game, don't rewrite them):
    - `ids.py`: `FILLER = NOTHING`, trap items at `TRAP_ID_OFFSET` and reward items at `REWARD_ID_OFFSET`
      (from `common/traps.py`, in that order, never renumbered).
    - `options.py`: `death_link` and every option in `TRAP_OPTIONS` (rewards, traps, gifting), in the
      "Multiworld" group.
    - `__init__.py`: rewards and `FILLER` are filler, traps are traps; the pool is padded with
      `filler_or_trap(self)` and `get_filler_item_name` returns `pick_reward(self)`; slot data has
      `death_link` and `**trap_slot_data(...)`.
    - `client.py`: no game-specific goal or item handling: the shared client counts the goal from `clear`
      events and turns traps and rewards into effects.
    - The example YAML lists every option with a comment, `reward_weights` included.

Bridge and AP tests (all required):

| Test | Script | What it proves |
|---|---|---|
| Bridge test | `tools/test_<rom>.lua` or `tools/test_bridge.lua` | locks, live unlocks, meter cap, events |
| **Locked cursor hold** | `tools/test_select_hold.lua` | idle 45 s on a locked character: no auto-pick |
| Seed generation | `ArchipelagoGenerate.exe` (free_pick + per_character YAMLs) | the world generates |
| End to end | `tools/test_e2e_<rom>.lua` + server + client | events become checks; items reach the game live |
| **DeathLink** | `tools/test_deathlink.lua` | a received death drops P1 to 1 health; the lost fight it causes is marked `dl=1` (not sent back) |
| **Traps and boosts** | `tools/test_effects.lua` | hit (-10% life), heal, meter charge, meter drain, button jam, reversed controls (Right held reads as Left every frame, wears off after 15 s) |
| Traps, gifts and TrapLink, both ways | two clients with `send_traps`, `receive_traps`, `trap_link` and `gifting` on | a lost round sends a trap that hits the other slot; a perfect sends a heal gift; a trap item in the pool hits once (not again on reconnect) |
| DeathLink, both ways | two clients with `death_link: true` on one server | losing a fight kills the other slot, and the other way round |
| **Rewards** | `tools/test_rewards.lua` | CPU Hit (-15% CPU life) goes through while Health Boost (P1 full) and CPU Meter Drain (CPU empty) wait; then each applies once useful: heal +30%, CPU meter to 0, P1 meter up |
| **Goal only from real clears** | two clients, `collect_mode: auto`; player A finishes while some of B's "Clear with ..." checks hold A's items | B's goal does NOT complete when A's collect checks those locations; it completes only when B's game reports a clear. The goal must be counted from the game's events, never from checked locations (collect, release and `!send` check locations too) |
| Tracker | open the client on a seed (free_pick and per_character) | buttons, super, characters, fights light up |
| Played session | the user plays | it feels right; nothing the scripts missed |

**When to run what**, so the suite doesn't grow with every game:

- **A new game** runs the whole checklist above, once.
- **A new feature** runs its own test in every game it touches (a new effect: `test_effects.lua` in each game).
  Older tests are not rerun.
- **A fix** reruns only the test that covers what it changed.
- Before a release, nothing extra: the results below are the record.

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

### Traps, gifts and TrapLink (2026-12-12, v0.2)
| Test | Result |
|---|---|
| test_effects.lua, ssf2t / sfa2 / vsav | ALL PASS in each: hit, heal, charge, drain, jam, reverse (Right held read as Left 60/60 frames, wears off) |
| joypad.get probe | a forced input is not read back at the next frame's start, so swapping held keys can't feed back |
| Two clients, no game (TrA ssf2t, TrB vsav) | lost round -> trap gift + TrapLink trap queued for TrB; perfect -> heal gift; clear -> heal+energy gift |
| Trap items from the pool | queued once per item; after a reconnect, applied ones are not queued again |
| TrapLink flood (goal + auto collect delivered ~15 traps) | capped: TrB got 6 (found by this test, cap added) |
| Seeds: 3 games with traps/gifts/TrapLink on; the examples/ files | generate |
| Not run | traps felt in a played session |

### Notice stuck on screen (fix, 2026-12-13)
| Test | Result |
|---|---|
| test_notices.lua, sfa2 (P1 idles, loses rounds; "Trap sent!" note per setback) | before: an expired notice stayed on screen for the rest of the fight (Fightcade's FBNeo keeps the last drawing while a script draws nothing). After `gui.clearuncommitted()` each frame: shown 4 s, then gone (screenshots at round start and mid-round) |

### Goal completed by another player's collect (fix, 2026-12-13)
Seen in a real session: Lantors3S (3rd Strike) finished, auto-collect checked TheRelay's (Alpha 2) "Clear with ..."
locations, and TheRelay's client counted those as clears and sent its goal. The client now counts clears from the
game's own `clear` events (apworld/common/client.py `goal_counts`, shared by every game); the tracker's clears too.

| Test | Result |
|---|---|
| Two clients (TrA ssf2t, TrB vsav), collect/release auto; 5 of TrB's clear checks hold TrA's items | TrA finished, collected (all 5 checked) and released: TrB did NOT complete. TrB's game then reported a clear: TrB completed |

### Rewards (2026-12-13)
Filler items became rewards: Health Boost, Meter Boost, CPU Hit, CPU Meter Drain (Training Session stays, weight 0).
Boosts wait in the bridge until they help. `test_effects.lua` now hurts P1 before its heal step (heal waits otherwise).

| Test | Result |
|---|---|
| `test_rewards.lua` ssf2t | ALL PASS: CPU 144 -> 123 past the waiting boosts; heal 72 -> 115; CPU meter emptied; P1 meter 0 -> 48 |
| `test_rewards.lua` sfa2 | ALL PASS: CPU 144 -> 123; heal 72 -> 115; CPU meter emptied; P1 meter 0 -> 48 |
| `test_rewards.lua` vsav | ALL PASS: CPU 288 -> 245; heal 144 -> 230; CPU stocks + meter emptied; P1 one stock (0 -> 152) |
| Seed from the 3 example YAMLs | Generates; 49 rewards in the pool (14 Health, 11 Meter, 13 CPU Hit, 11 CPU Drain) |
| Client (Alpha 2 slot), server `/send` of the 4 rewards + Training Session | 4 effects queued with stable ids; Training Session silent |
