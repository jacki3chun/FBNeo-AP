# FBNeo-AP

[Archipelago](https://archipelago.gg) multiworld randomizer support for arcade fighting games, played in
[Fightcade](https://www.fightcade.com/)'s FBNeo emulator through a Lua script. No game files are modified or
shipped: you bring the games through Fightcade.

Your **attack buttons**, **characters** and **super meter** become items spread across the multiworld. Locked
buttons do nothing, locked characters can't be picked on the select screen, and without the super item your meter
never fills. Winning arcade fights, rounds and clears sends checks to other players.

## Games

| Game | FBNeo ROM | Checks | Status |
|---|---|---|---|
| Super Street Fighter II Turbo | `ssf2t` | 12 fights, rounds, perfects, clears | Playable: tested end to end, played |
| Street Fighter Alpha 2 | `sfa2` | 8 fights, rounds, perfects, clears | Tested end to end, not played yet |
| Vampire Savior | `vsav` | 7 fights, clears (no rounds in this game) | Tested end to end, launched by a player |

"Tested end to end" means the scripted tests in [TESTING.md](TESTING.md) passed: locks, no auto-pick on a locked
character, meter cap, checks reaching the server and items reaching the game while it runs.

Each game has two modes (`character_mode`):

- **free_pick**: one set of checks that any unlocked character can earn.
- **per_character**: every character has their own fights, clear and super item. Much longer.

The goal is to clear arcade with a set number of different characters.

**DeathLink** (`death_link: true`): losing an arcade fight sends a death to the other DeathLink players; a
death you receive drops your fighter to 1 health in the next round. A loss caused by a received death isn't
sent back.

**Rewards**: your filler items help you in your next fights. **Health Boost** (+30% life), **Meter Boost**
(super meter filled; Vampire Savior: one more Special Stock), **CPU Hit** (the CPU loses 15% life) and **CPU Meter
Drain** (the CPU's meter emptied). Each waits until it helps: Health Boost until you've lost 30% of your life, Meter
Boost until your meter isn't full and your super is unlocked, CPU Meter Drain until the CPU has meter.
`reward_weights` sets how often each appears.

**Traps and gifts** (like 3SX-AP):

- Traps: **Hit Trap** (-10% life), **Meter Drain**, **Button Jam** (one button dead for 20 s) and **Reversed
  Controls** (left and right swapped for 15 s). They hit in your next live round. `trap_percentage` puts some in
  your own item pool (0 by default).
- `send_traps`: losing a round (Vampire Savior: a fight) sends a trap to other players, as a gift and over
  TrapLink. At most 6 a minute.
- `receive_traps` (off by default): traps from other players hit you. Otherwise trap gifts are sent back.
- `gifting`: perfect rounds and clears send a healing gift; healing and energy gifts you receive restore life or
  fill meter.

## Playing

You need Windows, [Fightcade](https://www.fightcade.com/) and [Archipelago](https://github.com/ArchipelagoMW/Archipelago/releases) 0.6.4 or newer.

1. In Fightcade, open each game you want and press **Test Game** once, so Fightcade downloads it. While it's
   open, set your P1 controls under *Input → Map game inputs*.
2. Download the game's `.apworld` from the [releases](../../releases) and double-click it to install it into
   Archipelago.
3. Make your options file: start from the game's file in `examples/` (also in the release zip), or Archipelago
   Launcher → **Generate Template Options**. Edit it and send it to whoever hosts. The host needs the same apworlds installed to generate (custom worlds can't be
   generated on the website, but the generated seed can be hosted there).
4. Archipelago Launcher → **<your game> Client** → connect to the room.
5. Click **Launch game** in the tracker on the right (or type `/launch`). The client finds Fightcade, installs the
   script next to its FBNeo and starts the game. If Fightcade isn't found, set its folder with
   `/fightcade C:\path\to\Fightcade`.
6. Insert coins (Alpha 2 and Vampire Savior take two per credit), press Start and play **arcade mode from the P1
   side**. Notices at the bottom of the game show items and checks; the tracker updates as you play.

Offline only: never use the script in Fightcade netplay.

Client commands: `/launch`, `/fightcade [PATH]`, `/unlocks`, `/goal`, `/datadir`.

## How it works

- `lua/ap/bridge.lua` runs inside FBNeo: it holds locked buttons released, keeps the cursor from picking a locked
  character (and the select timer from running out on one), caps the meter, and writes fight results to a file.
  `lua/profiles/<rom>.lua` holds each game's memory addresses.
- The Archipelago client (`apworld/common/client.py`, shared by every game) talks to the server and to the game
  through files in `%APPDATA%\FBNeo-AP\<rom>\`: `session.txt` (what's unlocked), `events.txt` (results) and
  `inbox.txt` (notices).
- `tools/build_apworld.py` builds one `.apworld` per game into `dist/`, each with the shared code and the Lua
  scripts inside.

## Adding a game

The tools in `tools/ramscan/` find a game's addresses with scripted runs and memory snapshots, and the tests in
`tools/` check the result. [TESTING.md](TESTING.md) lists every step and test a new game has to pass, and
[ROADMAP.md](ROADMAP.md) the state of each game and what's planned.

## License

MIT, see [LICENSE](LICENSE). Not affiliated with Capcom, Fightcade or the FBNeo team. Game names belong to their
owners.
