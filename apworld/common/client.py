"""Shared Archipelago client for FBNeo-AP games (copied into every game's apworld as `<world>/common`).

Talks to the Lua bridge (lua/ap/bridge.lua) through files in the data folder (%APPDATA%\\FBNeo-AP\\<rom>\\):
  session.txt     written here: settings and unlocks of the connected slot. AP mode while it exists.
  events.txt      appended by the bridge: rounds, fights, clears. Read here and turned into checks.
  inbox.txt       written here: notices for the game, "<id>|<text>" per line.
  inbox_done.txt  appended by the bridge: notices it has shown. Those are dropped from inbox.txt.
  deaths.txt      written here: DeathLinks received, "<id>|<source>" per line.
  deaths_done.txt appended by the bridge: deaths it has applied. Those are dropped from deaths.txt.
  effects.txt     written here: traps and gift boosts for the game, "<id>|<kind>|<source>" per line
                  (kinds: hit, drain, jam, reverse, heal, charge).
  effects_done.txt appended by the bridge: effects it has applied. Those are dropped from effects.txt.
The bridge knows nothing about Archipelago IDs: a game's client subclass turns items into unlock lines
(session_lines) and events into location names (locations_for).
"""

import asyncio
import os
import random
import subprocess
import sys
import time
import uuid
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
from . import traps as T

POLL_SECONDS = 0.5
NOTE_LIFETIME_SECONDS = 20  # notices the game hasn't shown by then are dropped
FIGHTCADE_CANDIDATES = [
    Path.home() / "Documents" / "Fightcade",
    Path.home() / "OneDrive" / "Documents" / "Fightcade",
    Path.home() / "Desktop" / "Fightcade",
    Path.home() / "Downloads" / "Fightcade",
    Path.home() / "Fightcade",
    Path(os.environ.get("APPDATA", "")) / "Fightcade",
    Path(os.environ.get("LOCALAPPDATA", "")) / "Fightcade",
    Path(os.environ.get("LOCALAPPDATA", "")) / "Programs" / "Fightcade",
    Path(os.environ.get("PROGRAMFILES", "C:/Program Files")) / "Fightcade",
    Path(os.environ.get("PROGRAMFILES(X86)", "C:/Program Files (x86)")) / "Fightcade",
]


def fightcade_from_registry() -> list[Path]:
    """Fightcade registers the fcade:// link handler as <Fightcade>\\emulator\\fcade.exe, wherever it's installed."""
    if sys.platform != "win32":
        return []

    import re
    import winreg

    found = []

    for root, key in ((winreg.HKEY_CURRENT_USER, r"Software\Classes\fcade\shell\open\command"),
                      (winreg.HKEY_CLASSES_ROOT, r"fcade\shell\open\command"),
                      (winreg.HKEY_LOCAL_MACHINE, r"Software\Classes\fcade\shell\open\command")):
        try:
            with winreg.OpenKey(root, key) as k:
                command = str(winreg.QueryValue(k, None))
        except OSError:
            continue

        match = re.match(r'\s*"?(.+?\.exe)', command, re.IGNORECASE)

        if match:
            exe = Path(match.group(1))
            found += [exe.parent.parent, exe.parent]  # <Fightcade>\emulator\fcade.exe

    return found


def fightcade_on_drives() -> list[Path]:
    import string

    drives = [Path(f"{d}:/") for d in string.ascii_uppercase if Path(f"{d}:/").exists()]
    return [d / sub for d in drives for sub in ("Fightcade", "Fightcade2", "Games/Fightcade", "Games/Fightcade2")]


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
    implement session_lines, locations_for and unlock_summary (goal_counts is shared: real clears only)."""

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
        self.cleared_chars: set[int] = set()  # from the game's "clear" events for this seed (see goal_counts)
        self.deaths: dict[str, str] = {}
        self.deaths_written = ""
        self.death_from = 0  # events.txt offset at connect: only later losses send a DeathLink
        self.effects: dict[str, str] = {}
        self.effects_written = ""
        self.trap_send_times: list[float] = []
        self.traplink_in_times: list[float] = []
        self.gift_boxes: dict = {}
        self.gifts_handled: set[str] = set()

    # ---- Game-specific hooks ----

    def session_lines(self, owned: set[str]) -> list[str]:
        """Unlock lines for session.txt, from the names of the items owned."""
        raise NotImplementedError

    def locations_for(self, kind: str, fields: dict[str, str]) -> list[str]:
        """Location names completed by one bridge event."""
        raise NotImplementedError

    def goal_counts(self) -> tuple[int, int]:
        """(done, needed): distinct characters the game has reported an arcade clear with, of those in the slot.
        Counted from the game's own "clear" events, never from checked locations: collect, release and !send
        check locations without the player clearing anything (a goal completed by someone else's collect)."""
        chars = {int(c) for c in self.slot_data.get("characters", list(self.ids.CHARACTERS))}
        return len(self.cleared_chars & chars), int(self.slot_data.get("goal_characters", 1))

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
            self.cleared_chars = set()  # rebuilt from events.txt, which is replayed from the start
            self.items_synced = -1
            self.events_offset = 0  # replay the game's events: checks the server already has are ignored
            events = self.path("events.txt")
            self.death_from = events.stat().st_size if events.exists() else 0
            self.session_written = ""
            asyncio.create_task(self.update_death_link(bool(self.slot_data.get("death_link"))))
            asyncio.create_task(self._after_connect())
            self.write_session()
            logger.info(f"Ready. Type /launch to start the game (data folder: {self.data_dir}).")
        elif cmd == "ReceivedItems":
            self.write_session()
            self._notify_items()
        elif cmd in ("Retrieved", "SetReply"):
            self._on_data(cmd, args)
        elif cmd == "Bounced" and "TrapLink" in args.get("tags", []):
            self._on_traplink(args.get("data", {}))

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
        first_sync = self.items_synced < 0

        for index, item in enumerate(self.items_received):
            name = self.item_names.lookup_in_game(item.item)
            new = not first_sync and index >= self.items_synced
            sender = "yourself" if item.player == self.slot else self.player_names.get(item.player, "someone")

            if name in T.TRAPS:
                # Every trap item reaches the game once: the id is stable, so reconnecting doesn't repeat it
                self.queue_effect(f"{self.room_seed}-{self.slot}-t{index}", T.TRAPS[name], f"{name} from {sender}")

                if new and self.slot_data.get("trap_link") and self._rate_ok(self.trap_send_times):
                    asyncio.create_task(self._send_traplink(name))
            elif name in T.REWARDS:
                # Rewards reach the game once, like traps (stable id), and wait there until they are useful
                self.queue_effect(f"{self.room_seed}-{self.slot}-t{index}", T.REWARDS[name], f"{name} from {sender}")
            elif new and name != self.ids.FILLER:
                self.queue_note(f"Got {name} from {sender}")

        self.items_synced = len(self.items_received)

    # ---- Effects (traps and gift boosts) -> effects.txt ----

    def _effects_done(self) -> set[str]:
        done_path = self.path("effects_done.txt")
        return set(done_path.read_text(encoding="utf-8", errors="replace").split()) if done_path.exists() else set()

    def queue_effect(self, effect_id: str, kind: str, source: str) -> None:
        if effect_id not in self.effects and effect_id not in self._effects_done():
            self.effects[effect_id] = f"{kind}|{clean(source)}"

    def _sync_effects(self) -> None:
        done = self._effects_done()
        self.effects = {k: v for k, v in self.effects.items() if k not in done}
        text = "".join(f"{k}|{v}\n" for k, v in self.effects.items())

        if text != self.effects_written:
            write_atomic(self.path("effects.txt"), text)
            self.effects_written = text

    @staticmethod
    def _rate_ok(times: list[float]) -> bool:
        """At most TRAP_SEND_LIMIT a minute (a collect or a loop can deliver dozens of traps at once)."""
        now = time.time()
        times[:] = [t for t in times if now - t < T.TRAP_SEND_WINDOW]

        if len(times) >= T.TRAP_SEND_LIMIT:
            return False

        times.append(now)
        return True

    def _random_trap(self) -> str:
        weights = {k: w for k, w in self.slot_data.get("trap_weights", {}).items() if w > 0}
        return random.choices(list(weights), list(weights.values()))[0] if weights else "hit"

    def _match_trap(self, name: str) -> str:
        if name in T.TRAPS:
            return T.TRAPS[name]

        lower = name.lower()

        for key, words in T.TRAPLINK_NAMES.items():
            if any(word in lower for word in words):
                return key

        return self._random_trap()

    # ---- TrapLink ----

    async def _after_connect(self) -> None:
        tags = set(self.tags)

        if self.slot_data.get("trap_link"):
            tags.add("TrapLink")

        if tags != self.tags:
            self.tags = tags
            await self.send_msgs([{"cmd": "ConnectUpdate", "tags": list(self.tags)}])

        if self.slot_data.get("gifting"):
            keys = [self.gift_boxes_key, self.gift_box_key(self.slot)]
            await self._open_gift_box()
            await self.send_msgs([{"cmd": "Get", "keys": keys}, {"cmd": "SetNotify", "keys": keys}])

    async def _send_traplink(self, trap_name: str) -> None:
        await self.send_msgs([{
            "cmd": "Bounce",
            "tags": ["TrapLink"],
            "data": {"time": time.time(), "source": self.player_names.get(self.slot, ""), "trap_name": trap_name},
        }])

    def _on_traplink(self, data: dict) -> None:
        if not self.slot_data.get("trap_link") or data.get("source") == self.player_names.get(self.slot):
            return

        source = data.get("source", "someone")

        if not self.slot_data.get("receive_traps"):
            logger.info(f"Ignored a TrapLink trap from {source} (Receive Traps is off).")
            return

        if not self._rate_ok(self.traplink_in_times):
            logger.info(f"Ignored a TrapLink trap from {source}: already {T.TRAP_SEND_LIMIT} in the last minute.")
            return

        name = str(data.get("trap_name", ""))
        self.queue_effect(f"l{time.time_ns()}", self._match_trap(name), f"{name} from {source} (TrapLink)")

    async def _send_caused_trap(self, reason: str) -> None:
        """send_traps: sabotage another player (gift, and TrapLink if allowed), at most TRAP_SEND_LIMIT a minute."""
        if not self._rate_ok(self.trap_send_times):
            logger.info(f"Trap not sent ({reason}): already {T.TRAP_SEND_LIMIT} in the last minute.")
            return

        sent_to: list[str] = []

        if self.slot_data.get("gifting"):
            recipients = self._gift_recipients(["Trap"], require=T.TRAP_TRAITS)

            if recipients:
                name, traits = random.choice(T.TRAP_GIFTS)
                receiver = random.choice(recipients)
                await self._put_gift(receiver, name, traits)
                sent_to.append(f"{name} to {self.player_names.get(receiver, f'Player {receiver}')}")

        if self.slot_data.get("send_traps_traplink", 1) and self.slot_data.get("trap_link"):
            trap_name = random.choice(T.TRAP_LINK_SENT)
            await self._send_traplink(trap_name)
            sent_to.append(f"{trap_name} to TrapLink")

        if not sent_to:
            logger.debug(f"No one to send a trap to ({reason}).")
            return

        logger.info(f"Trap sent ({reason}): {', '.join(sent_to)}.")
        self.queue_note(f"Trap sent! ({reason})")

    # ---- Gifting (data version 3) ----

    @property
    def gift_boxes_key(self) -> str:
        return f"GiftBoxes;{self.team}"

    def gift_box_key(self, slot: int, team: Optional[int] = None) -> str:
        return f"GiftBox;{self.team if team is None else team};{slot}"

    def _on_data(self, cmd: str, args: dict) -> None:
        values = args.get("keys", {}) if cmd == "Retrieved" else {args.get("key"): args.get("value")}

        if self.gift_boxes_key in values:
            self.gift_boxes = values[self.gift_boxes_key] or {}

        if self.slot is not None and self.gift_box_key(self.slot) in values:
            gifts = values[self.gift_box_key(self.slot)] or {}

            if gifts:
                asyncio.create_task(self._receive_gifts(gifts))

    async def _open_gift_box(self) -> None:
        traits = sorted(t for kind, ts in T.GIFT_TRAITS.items() for t in ts
                        if kind != "trap" or self.slot_data.get("receive_traps"))
        box = {
            "is_open": True,
            "accepts_any_gift": False,
            "desired_traits": traits,
            "minimum_gift_data_version": T.GIFT_DATA_VERSION,
            "maximum_gift_data_version": T.GIFT_DATA_VERSION,
        }
        await self.send_msgs([
            {"cmd": "Set", "key": self.gift_boxes_key, "default": {}, "want_reply": False,
             "operations": [{"operation": "update", "value": {str(self.slot): box}}]},
            {"cmd": "Set", "key": self.gift_box_key(self.slot), "default": {}, "want_reply": False,
             "operations": [{"operation": "default", "value": {}}]},
        ])

    async def _receive_gifts(self, gifts: dict) -> None:
        for gift_id, gift in list(gifts.items()):
            if gift_id in self.gifts_handled:
                continue

            self.gifts_handled.add(gift_id)
            await self.send_msgs([{"cmd": "Set", "key": self.gift_box_key(self.slot), "default": {},
                                   "want_reply": False, "operations": [{"operation": "pop", "value": gift_id}]}])

            if not isinstance(gift, dict):
                continue

            sender = self.player_names.get(int(gift.get("sender_slot", 0)), "someone")
            item_name = str(gift.get("item_name", "a gift"))

            if gift.get("is_refund"):
                logger.info(f"{sender} sent back {item_name}.")
                continue

            effect = self._gift_effect(gift)

            if effect is None or (effect == "trap" and not self.slot_data.get("receive_traps")):
                await self._refund_gift(gift)
                why = "Receive Traps is off" if effect == "trap" else "nothing in this game uses it"
                logger.info(f"Sent back {item_name} from {sender}: {why}.")
                continue

            amount = max(1, min(int(gift.get("amount", 1)), 3))
            logger.info(f"Gift from {sender}: {item_name} x{amount}.")

            for n in range(amount):
                kind = self._random_trap() if effect == "trap" else effect
                self.queue_effect(f"g{gift_id}_{n}", kind, f"{item_name} from {sender}")

    @staticmethod
    def _gift_effect(gift: dict) -> Optional[str]:
        names = [t.get("trait") for t in gift.get("traits", []) or [] if isinstance(t, dict)]

        if any(T.TRAIT_TO_EFFECT.get(n) == "trap" for n in names):
            return "trap"  # a trap that also heals is still a trap

        for name in names:
            if name in T.TRAIT_TO_EFFECT:
                return T.TRAIT_TO_EFFECT[name]

        return None

    async def _refund_gift(self, gift: dict) -> None:
        refund = dict(gift)
        refund["is_refund"] = True
        key = self.gift_box_key(int(gift.get("sender_slot", 0)), int(gift.get("sender_team", self.team)))
        await self.send_msgs([{"cmd": "Set", "key": key, "default": {}, "want_reply": False,
                               "operations": [{"operation": "update", "value": {refund["id"]: refund}}]}])

    def _gift_recipients(self, traits: list[str], require: Optional[set[str]] = None) -> list[int]:
        """Open boxes that accept these traits; with `require`, only boxes that explicitly want one of those."""
        recipients = []

        for slot_text, box in self.gift_boxes.items():
            try:
                slot = int(slot_text)
            except ValueError:
                continue

            if slot == self.slot or not isinstance(box, dict) or not box.get("is_open"):
                continue

            if not (box.get("minimum_gift_data_version", 0) <= T.GIFT_DATA_VERSION
                    <= box.get("maximum_gift_data_version", T.GIFT_DATA_VERSION)):
                continue

            desired = set(box.get("desired_traits", []))

            if (require & desired) if require is not None else (box.get("accepts_any_gift") or set(traits) & desired):
                recipients.append(slot)

        return recipients

    async def _send_gift(self, reason: str) -> None:
        if not self.slot_data.get("gifting"):
            return

        item_name, traits = T.GIFTS_SENT[reason]
        recipients = self._gift_recipients([t for t, _ in traits])

        if not recipients:
            return

        receiver = random.choice(recipients)
        await self._put_gift(receiver, item_name, traits)
        name = self.player_names.get(receiver, f"Player {receiver}")
        logger.info(f"Sent a {item_name} to {name}.")
        self.queue_note(f"Gift sent: {item_name} to {name}")

    async def _put_gift(self, receiver: int, item_name: str, traits: list[tuple[str, float]]) -> None:
        gift_id = uuid.uuid4().hex
        gift = {
            "id": gift_id,
            "item_name": item_name,
            "amount": 1,
            "traits": [{"trait": t, "quality": q, "duration": 1.0} for t, q in traits],
            "sender_slot": self.slot,
            "receiver_slot": receiver,
            "sender_team": self.team,
            "receiver_team": self.team,
            "is_refund": False,
        }
        await self.send_msgs([{"cmd": "Set", "key": self.gift_box_key(receiver), "default": {}, "want_reply": False,
                               "operations": [{"operation": "update", "value": {gift_id: gift}}]}])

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

        cleared_before = len(self.cleared_chars)

        for kind, fields in self._read_events():
            if kind == "clear" and fields.get("char", "").isdigit():
                self.cleared_chars.add(int(fields["char"]))

            if fields["_new"] == "1":
                await self._on_new_event(kind, fields)

            for name in self.locations_for(kind, fields):
                location = self.ids.LOCATION_TABLE.get(name)

                if location in self.missing_locations:
                    found.add(location)
                    self.queue_note(f"Check: {name}")

        if found:
            await self.check_locations(found)

        self._sync_inbox()
        self._sync_deaths()
        self._sync_effects()

        if len(self.cleared_chars) != cleared_before:
            self._refresh_tracker()

        await self._check_goal()

    async def _on_new_event(self, kind: str, fields: dict[str, str]) -> None:
        """Events from after connecting (not replayed ones): DeathLink, traps sent, gifts sent."""
        if kind == "lost":
            await self._send_death(fields)
        elif kind in ("setback", "success") and self.slot_data.get("send_traps", "off") == f"on_{kind}":
            await self._send_caused_trap(fields.get("why", kind))
        elif kind == "round" and fields.get("perfect") == "1":
            await self._send_gift("perfect")
        elif kind == "clear":
            await self._send_gift("clear")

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
        given = Path(folder.strip().strip('"'))
        # Accept the Fightcade folder, its emulator or emulator\\fbneo folder, or fcadefbneo.exe itself
        path = next((p for p in [given, *given.parents]
                     if (p / "emulator" / "fbneo" / "fcadefbneo.exe").exists()), None)

        if path is None:
            logger.info(f"No Fightcade in {given}: it needs emulator\\fbneo\\fcadefbneo.exe inside.")
            return

        logger.info(f"Fightcade folder set: {path}")

        ap_root().mkdir(parents=True, exist_ok=True)
        self._fightcade_setting().write_text(str(path), encoding="utf-8")

    def fightcade_dir(self) -> Optional[Path]:
        setting = self._fightcade_setting()
        candidates = [Path(setting.read_text(encoding="utf-8").strip())] if setting.exists() else []

        try:
            registered = fightcade_from_registry()
        except Exception:  # never let detection break launching
            registered = []

        for folder in candidates + registered + FIGHTCADE_CANDIDATES + fightcade_on_drives():
            try:
                if (folder / "emulator" / "fbneo" / "fcadefbneo.exe").exists():
                    return folder
            except OSError:
                continue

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
            logger.info("Fightcade not found. Open Fightcade once (so Windows knows where it is), or set its folder "
                        "with /fightcade PATH: the folder that contains \"emulator\", for example "
                        "/fightcade C:\\Games\\Fightcade")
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
