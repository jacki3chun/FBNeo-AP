"""Shared Archipelago client for FBNeo-AP games (copied into every game's apworld as `<world>/common`).

Talks to the Lua bridge (lua/ap/bridge.lua) through files in the data folder (%APPDATA%\\FBNeo-AP\\<rom>\\):
  session.txt     written here: settings and unlocks of the connected slot. AP mode while it exists.
  events.txt      appended by the bridge: rounds, fights, clears. Read here and turned into checks.
  inbox.txt       written here: notices for the game, "<id>|<text>" per line.
  inbox_done.txt  appended by the bridge: notices it has shown. Those are dropped from inbox.txt.
  deaths.txt      written here: DeathLinks received, "<id>|<source>" per line.
  deaths_done.txt appended by the bridge: deaths it has applied. Those are dropped from deaths.txt.
The bridge knows nothing about Archipelago IDs: a game's client subclass turns items into unlock lines
(session_lines) and events into location names (locations_for).
"""

import asyncio
import os
import subprocess
import sys
import time
from pathlib import Path
from types import ModuleType
from typing import Optional

from CommonClient import (
    ClientCommandProcessor,
    CommonContext,
    get_base_parser,
    gui_enabled,
    handle_url_arg,
    logger,
    server_loop,
)
from NetUtils import ClientStatus

from . import PROTOCOL_VERSION

POLL_SECONDS = 0.5
NOTE_LIFETIME_SECONDS = 20  # notices the game hasn't shown by then are dropped
FIGHTCADE_CANDIDATES = [
    Path.home() / "Documents" / "Fightcade",
    Path.home() / "OneDrive" / "Documents" / "Fightcade",
    Path.home() / "Fightcade",
    Path(os.environ.get("LOCALAPPDATA", "")) / "Fightcade",
    Path("C:/Fightcade"),
    Path("D:/Fightcade"),
]


LUA_FOLDER = "fbneoap"  # inside Fightcade's emulator\\fbneo folder


def ap_root() -> Path:
    base = Path(os.environ.get("APPDATA", Path.home() / "AppData" / "Roaming"))
    return base / "FBNeo-AP"


def write_atomic(path: Path, text: str) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    os.replace(tmp, path)


def clean(text: str) -> str:
    """Notice text can't hold line breaks or the field separator."""
    return " ".join(str(text).replace("|", "/").split())


class FBNeoCommandProcessor(ClientCommandProcessor):
    ctx: "FBNeoContext"

    def _cmd_launch(self) -> bool:
        """Start the game in Fightcade's FBNeo with the Archipelago bridge."""
        return self.ctx.launch_game()

    def _cmd_fightcade(self, *path: str) -> bool:
        """Show or set the Fightcade folder (the one that contains "emulator")."""
        if path:
            self.ctx.set_fightcade_dir(" ".join(path))
        folder = self.ctx.fightcade_dir()
        logger.info(f"Fightcade folder: {folder}" if folder else "Fightcade not found. Set it with /fightcade PATH")
        return True

    def _cmd_datadir(self) -> bool:
        """Show the folder the client and the game share."""
        logger.info(str(self.ctx.data_dir))
        return True

    def _cmd_unlocks(self) -> bool:
        """List what is unlocked."""
        for line in self.ctx.unlock_summary():
            logger.info(line)
        return True

    def _cmd_goal(self) -> bool:
        """Show progress toward the goal."""
        logger.info(self.ctx.goal_text())
        return True


class FBNeoContext(CommonContext):
    """Base client. Subclasses set `ids` (the game's ids module: GAME, ROM, LOCATION_TABLE, FILLER) and
    implement session_lines, locations_for, goal_counts and unlock_summary."""

    ids: ModuleType
    items_handling = 0b111  # items from other worlds, own world and starting inventory
    want_slot_data = True
    command_processor = FBNeoCommandProcessor

    def __init__(self, server_address: Optional[str], password: Optional[str], data_dir: Optional[str]) -> None:
        super().__init__(server_address, password)
        self.data_dir = Path(data_dir) if data_dir else ap_root() / self.ids.ROM
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.slot_data: dict = {}
        self.room_seed = ""
        self.session_written = ""
        self.events_offset = 0
        self.items_synced = -1  # items present on connect get no notices
        self.inbox: dict[str, tuple[str, float]] = {}
        self.inbox_written = ""
        self.goal_sent = False
        self.deaths: dict[str, str] = {}
        self.deaths_written = ""
        self.death_from = 0  # events.txt offset at connect: only later losses send a DeathLink

    # ---- Game-specific hooks ----

    def session_lines(self, owned: set[str]) -> list[str]:
        """Unlock lines for session.txt, from the names of the items owned."""
        raise NotImplementedError

    def locations_for(self, kind: str, fields: dict[str, str]) -> list[str]:
        """Location names completed by one bridge event."""
        raise NotImplementedError

    def goal_counts(self) -> tuple[int, int]:
        """(done, needed) for the goal."""
        raise NotImplementedError

    def unlock_summary(self) -> list[str]:
        raise NotImplementedError

    def goal_text(self) -> str:
        if not self.slot_data:
            return "Not connected."
        done, needed = self.goal_counts()
        return f"Goal: {done} of {needed} done."

    # ---- Connection ----

    def path(self, name: str) -> Path:
        return self.data_dir / name

    async def server_auth(self, password_requested: bool = False) -> None:
        if password_requested and not self.password:
            await super().server_auth(password_requested)

        await self.get_username()
        await self.send_connect()

    def on_package(self, cmd: str, args: dict) -> None:
        if cmd == "RoomInfo":
            self.room_seed = str(args.get("seed_name", ""))
        elif cmd == "Connected":
            self.slot_data = args.get("slot_data", {})
            self.goal_sent = False
            self.items_synced = -1
            self.events_offset = 0  # replay the game's events: checks the server already has are ignored
            events = self.path("events.txt")
            self.death_from = events.stat().st_size if events.exists() else 0
            self.session_written = ""
            asyncio.create_task(self.update_death_link(bool(self.slot_data.get("death_link"))))
            self.write_session()
            logger.info(f"Ready. Type /launch to start the game (data folder: {self.data_dir}).")
        elif cmd == "ReceivedItems":
            self.write_session()
            self._notify_items()

        if cmd in ("Connected", "ReceivedItems", "RoomUpdate"):
            self._refresh_tracker(rebuild=cmd == "Connected")

    def _refresh_tracker(self, rebuild: bool = False) -> None:
        ui = self.ui

        if ui is None or not hasattr(ui, "item_panel"):
            return

        try:
            ui.build_item_panel() if rebuild else ui.update_item_panel()
        except Exception as e:  # the tracker must never break the client
            logger.debug(f"Tracker: {e}")

    def make_gui(self):
        from . import gui

        return gui.make_gui(super().make_gui())

    # ---- Items -> session.txt ----

    def owned(self) -> set[str]:
        return {self.item_names.lookup_in_game(item.item) for item in self.items_received}

    def write_session(self) -> None:
        if not self.slot_data:
            return

        lines = [f"protocol={PROTOCOL_VERSION}", f"seed={self.room_seed}", f"slot={self.slot}"]
        text = "\n".join(lines + self.session_lines(self.owned())) + "\n"

        if text != self.session_written:
            write_atomic(self.path("session.txt"), text)
            self.session_written = text

    def end_session(self) -> None:
        """Takes the game out of Archipelago mode."""
        try:
            self.path("session.txt").unlink(missing_ok=True)
        except OSError as e:
            logger.warning(f"Couldn't remove session.txt: {e}")

    # ---- Notices ----

    def queue_note(self, text: str) -> None:
        note_id = f"{self.room_seed}-{self.slot}-{time.time_ns()}"
        self.inbox[note_id] = (clean(text), time.time())

    def _notify_items(self) -> None:
        if self.items_synced >= 0:
            for item in self.items_received[self.items_synced:]:
                name = self.item_names.lookup_in_game(item.item)

                if name == self.ids.FILLER:
                    continue

                sender = "yourself" if item.player == self.slot else self.player_names.get(item.player, "someone")
                self.queue_note(f"Got {name} from {sender}")

        self.items_synced = len(self.items_received)

    def _sync_inbox(self) -> None:
        done_path = self.path("inbox_done.txt")
        done = set(done_path.read_text(encoding="utf-8").split()) if done_path.exists() else set()
        now = time.time()
        self.inbox = {k: v for k, v in self.inbox.items()
                      if k not in done and now - v[1] < NOTE_LIFETIME_SECONDS}
        text = "".join(f"{k}|{text}\n" for k, (text, _) in self.inbox.items())

        if text != self.inbox_written:
            write_atomic(self.path("inbox.txt"), text)
            self.inbox_written = text

    # ---- events.txt -> checks ----

    def on_deathlink(self, data: dict) -> None:
        super().on_deathlink(data)
        source = data.get("source", "someone")
        cause = data.get("cause") or ""
        self.deaths[f"d{time.time_ns()}"] = clean(f"{source}" + (f" ({cause})" if cause else ""))
        logger.info(f"DeathLink from {source}: you're down to 1 health next round.")
        self._sync_deaths()

    def _sync_deaths(self) -> None:
        done_path = self.path("deaths_done.txt")
        done = set(done_path.read_text(encoding="utf-8", errors="replace").split()) if done_path.exists() else set()
        self.deaths = {k: v for k, v in self.deaths.items() if k not in done}
        text = "".join(f"{k}|{v}\n" for k, v in self.deaths.items())

        if text != self.deaths_written:
            write_atomic(self.path("deaths.txt"), text)
            self.deaths_written = text

    async def _send_death(self, fields: dict[str, str]) -> None:
        if "DeathLink" not in self.tags or fields.get("dl") == "1":
            return  # off, or this loss came from someone else's death: don't bounce it back

        name = self.player_names.get(self.slot, "Player")
        await self.send_death(f"{name} lost arcade fight {fields.get('n', '?')}.")
        self.queue_note("DeathLink sent")

    def _read_events(self) -> list[tuple[str, dict[str, str]]]:
        path = self.path("events.txt")

        if not path.exists():
            return []

        with path.open("rb") as f:
            f.seek(self.events_offset)
            data = f.read()

        # Only whole lines: the game may be writing the last one
        end = data.rfind(b"\n") + 1
        self.events_offset += end
        events = []

        start = self.events_offset - end

        for raw in data[:end].splitlines(keepends=True):
            line_start, start = start, start + len(raw)
            parts = raw.decode("utf-8", "replace").split()

            if not parts:
                continue

            fields = dict(p.split("=", 1) for p in parts[1:] if "=" in p)
            fields["_new"] = "1" if line_start >= self.death_from else "0"

            if fields.get("seed") == self.room_seed:
                events.append((parts[0], fields))

        return events

    async def poll_game(self) -> None:
        if not self.slot or not self.slot_data:
            return

        self.write_session()
        found = set()

        for kind, fields in self._read_events():
            if kind == "lost" and fields["_new"] == "1":
                await self._send_death(fields)

            for name in self.locations_for(kind, fields):
                location = self.ids.LOCATION_TABLE.get(name)

                if location in self.missing_locations:
                    found.add(location)
                    self.queue_note(f"Check: {name}")

        if found:
            await self.check_locations(found)

        self._sync_inbox()
        self._sync_deaths()
        await self._check_goal()

    async def _check_goal(self) -> None:
        if self.goal_sent:
            return

        done, needed = self.goal_counts()

        if done >= needed:
            self.goal_sent = True
            await self.send_msgs([{"cmd": "StatusUpdate", "status": ClientStatus.CLIENT_GOAL}])
            logger.info("Goal complete!")
            self.queue_note("GOAL COMPLETE!")

    # ---- Launching the game ----

    def _fightcade_setting(self) -> Path:
        return ap_root() / "fightcade_path.txt"

    def set_fightcade_dir(self, folder: str) -> None:
        path = Path(folder.strip('"'))

        if not (path / "emulator" / "fbneo" / "fcadefbneo.exe").exists():
            logger.info(f"No emulator\\fbneo\\fcadefbneo.exe in {path}")
            return

        ap_root().mkdir(parents=True, exist_ok=True)
        self._fightcade_setting().write_text(str(path), encoding="utf-8")

    def fightcade_dir(self) -> Optional[Path]:
        setting = self._fightcade_setting()
        candidates = [Path(setting.read_text(encoding="utf-8").strip())] if setting.exists() else []

        for folder in candidates + FIGHTCADE_CANDIDATES:
            if (folder / "emulator" / "fbneo" / "fcadefbneo.exe").exists():
                return folder

        return None

    def install_lua(self, emu_dir: Path) -> str:
        """Copies the bridge scripts out of the apworld (so they always match this client) into a folder next to
        Fightcade's FBNeo, and returns their path relative to it. FBNeo takes the script path on its command line
        and reads "-x" inside it as an option and won't take a quoted path, so no user folder (which may have
        a hyphen or a space) may appear in it."""
        import pkgutil

        package = type(self).__module__.rsplit(".", 1)[0]  # the game's apworld package
        lua_dir = emu_dir / LUA_FOLDER

        for rel in ["ap_bridge.lua", "ap/bridge.lua", f"profiles/{self.ids.ROM}.lua"]:
            data = pkgutil.get_data(package, f"lua/{rel}")

            if data is None:
                raise FileNotFoundError(rel)

            target = lua_dir / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)

        return f"{LUA_FOLDER}\\ap_bridge.lua"

    def launch_game(self) -> bool:
        rom = self.ids.ROM
        folder = self.fightcade_dir()

        if folder is None:
            logger.info("Fightcade not found. Set its folder with /fightcade PATH (the one that contains \"emulator\").")
            return False

        emu_dir = folder / "emulator" / "fbneo"

        if not (emu_dir / "ROMs" / f"{rom}.zip").exists():
            logger.info(f"{rom}.zip isn't in {emu_dir / 'ROMs'}. Open the game once in Fightcade to download it.")
            return False

        try:
            script = self.install_lua(emu_dir)
        except Exception as e:
            logger.error(f"Couldn't install the bridge scripts: {e}")
            return False

        env = dict(os.environ, FBNEO_AP_DATA=str(self.data_dir))
        flags = getattr(subprocess, "DETACHED_PROCESS", 0) | getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0)
        subprocess.Popen([str(emu_dir / "fcadefbneo.exe"), rom, script], cwd=str(emu_dir), env=env,
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         creationflags=flags)
        logger.info("Starting the game. Play arcade mode from the P1 side; offline only (not in Fightcade netplay).")
        return True

    async def shutdown(self) -> None:
        self.end_session()
        await super().shutdown()


async def game_loop(ctx: FBNeoContext) -> None:
    while not ctx.exit_event.is_set():
        try:
            await ctx.poll_game()
        except Exception as e:  # keep the loop alive on a bad file read
            logger.exception(f"Error talking to the game: {e}")

        await asyncio.sleep(POLL_SECONDS)


def run_client(context_class: type, log_name: str, launch_args: tuple[str, ...]) -> None:
    import Utils

    Utils.init_logging(log_name, exception_logger="Client")
    game = context_class.ids.GAME
    rom = context_class.ids.ROM

    async def main(args) -> None:
        ctx = context_class(args.connect, args.password, args.data_dir)
        ctx.server_task = asyncio.create_task(server_loop(ctx), name="ServerLoop")

        if gui_enabled:
            ctx.run_gui()

        ctx.run_cli()
        game_task = asyncio.create_task(game_loop(ctx), name="GameLoop")
        await ctx.exit_event.wait()
        ctx.server_address = None
        await ctx.shutdown()
        game_task.cancel()

    parser = get_base_parser(description=f"{game} Archipelago client (FBNeo-AP).")
    parser.add_argument("--data-dir", default=None,
                        help=f"folder shared with the game (default %%APPDATA%%\\FBNeo-AP\\{rom})")
    parser.add_argument("url", default="", type=str, nargs="?", help="Archipelago connection url")
    args = parser.parse_args(launch_args)
    args = handle_url_arg(args, parser=parser)

    try:
        import colorama

        colorama.just_fix_windows_console()
    except Exception:
        pass

    asyncio.run(main(args))
