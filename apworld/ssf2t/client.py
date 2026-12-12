"""Archipelago client for Super Street Fighter II Turbo. The shared parts are in common/client.py."""

from . import ids
from .common.client import FBNeoContext, run_client


class SSF2TContext(FBNeoContext):
    game = ids.GAME
    ids = ids

    @property
    def per_character(self) -> bool:
        return self.slot_data.get("character_mode") == "per_character"

    def session_lines(self, owned: set[str]) -> list[str]:
        sd = self.slot_data
        lines = [
            f"lock_buttons={sd.get('lock_buttons', 1)}",
            f"lock_characters={sd.get('lock_characters', 1)}",
            f"lock_super={sd.get('lock_super', 1)}",
            "buttons=" + ",".join(code for name, code in ids.BUTTON_CODES.items() if name in owned),
            "characters=" + ",".join(str(c) for c in ids.CHARACTERS if ids.character_item(c) in owned),
            f"super={int(ids.SUPER_ITEM in owned)}",
        ]

        if self.per_character:
            lines.append("super_chars=" + ",".join(str(c) for c in ids.CHARACTERS if ids.super_item(c) in owned))

        return lines

    def locations_for(self, kind: str, f: dict[str, str]) -> list[str]:
        try:
            char = int(f.get("char", "-1"))
            fight = int(f.get("fight", f.get("n", "0")))
        except ValueError:
            return []

        if char not in ids.CHARACTERS:
            return []

        if kind == "round":
            perfect = f.get("perfect") == "1"
            if self.per_character:
                return [ids.char_perfect_location(char)] if perfect else []
            names = [ids.round_location(fight)]
            if perfect:
                names.append(ids.perfect_location(ids.perfect_tier(fight)))
            return names

        if kind == "fight" and 1 <= fight <= ids.ARCADE_FIGHTS:
            return [ids.char_fight_location(char, fight) if self.per_character else ids.fight_location(fight)]

        if kind == "clear":
            return [ids.char_clear_location(char) if self.per_character else ids.clear_location(char)]

        return []

    def goal_counts(self) -> tuple[int, int]:
        chars = self.slot_data.get("characters", list(ids.CHARACTERS))
        names = [ids.char_clear_location(c) if self.per_character else ids.clear_location(c) for c in chars]
        cleared = sum(1 for n in names if ids.LOCATION_TABLE[n] in self.checked_locations)
        return cleared, int(self.slot_data.get("goal_characters", 1))

    def goal_text(self) -> str:
        if not self.slot_data:
            return "Not connected."
        cleared, needed = self.goal_counts()
        return f"Goal: clear arcade with {needed} different character(s). Done: {cleared}."

    def unlock_summary(self) -> list[str]:
        owned = self.owned()
        return [
            "Buttons: " + (", ".join(b for b in ids.BUTTONS if b in owned) or "none"),
            "Characters: " + (", ".join(ids.CHARACTERS[c] for c in ids.CHARACTERS
                                        if ids.character_item(c) in owned) or "none"),
            "Super Combo: " + (", ".join(n for n in sorted(owned) if n.startswith(ids.SUPER_ITEM)) or "locked"),
        ]


def launch(*launch_args: str) -> None:
    run_client(SSF2TContext, "SSF2TClient", launch_args)
