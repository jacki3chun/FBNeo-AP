import math
from typing import Any, Callable, ClassVar, Optional

from BaseClasses import CollectionState, Item, ItemClassification, Location, Region, Tutorial
from Options import OptionError
from worlds.AutoWorld import WebWorld, World
from worlds.LauncherComponents import Component, Type, components, launch_subprocess

from . import ids
from .common import PROTOCOL_VERSION
from .common.traps import filler_or_trap, pick_reward, trap_slot_data
from .options import SSF2TOptions, option_groups

GAME = ids.GAME


def launch_client(*args: str) -> None:
    from .client import launch

    launch_subprocess(launch, name="SSF2TClient", args=args)


components.append(Component(f"{GAME} Client", func=launch_client, component_type=Type.CLIENT))


class SSF2TItem(Item):
    game = GAME


class SSF2TLocation(Location):
    game = GAME


class SSF2TWebWorld(WebWorld):
    theme = "partyTime"
    option_groups = option_groups
    tutorials = [
        Tutorial(
            "Setup Guide",
            f"How to set up {GAME} (FBNeo through Fightcade) for Archipelago.",
            "English",
            "setup_en.md",
            "setup/en",
            ["FBNeo-AP contributors"],
        ),
    ]


class SSF2TWorld(World):
    """Super Street Fighter II Turbo, played in Fightcade's FBNeo with a Lua bridge.
    Fight through arcade mode while your buttons, characters and Super Combos are scattered across the
    multiworld."""

    game = GAME
    web = SSF2TWebWorld()
    options_dataclass = SSF2TOptions
    options: SSF2TOptions
    topology_present = False

    item_name_to_id: ClassVar[dict[str, int]] = ids.ITEM_TABLE
    location_name_to_id: ClassVar[dict[str, int]] = ids.LOCATION_TABLE

    item_name_groups: ClassVar[dict[str, set[str]]] = {
        "Buttons": set(ids.BUTTONS),
        "Punches": set(ids.PUNCHES),
        "Kicks": set(ids.KICKS),
        "Characters": {ids.character_item(c) for c in ids.CHARACTERS},
        "Super Combos": {ids.SUPER_ITEM} | {ids.super_item(c) for c in ids.CHARACTERS},
    }

    @property
    def per_character(self) -> bool:
        return self.options.character_mode == self.options.character_mode.option_per_character

    @property
    def characters_locked(self) -> bool:
        return self.per_character or bool(self.options.lock_characters)

    def generate_early(self) -> None:
        names = [n for n in ids.CHARACTERS.values() if n in self.options.included_characters.value]

        if not names:
            raise OptionError(f"{self.player_name}: included_characters is empty")

        self.characters: list[int] = [ids.CHARACTER_IDS[n] for n in names]
        self.starting_characters: list[int] = []

        if self.characters_locked:
            count = min(self.options.starting_characters.value, len(self.characters))
            self.starting_characters = self.random.sample(self.characters, count)

        self.goal_characters = min(self.options.goal_characters.value, len(self.characters))
        self.overflow_items: list[str] = []

    # ---- Logic ----
    # `cid` is a character id in per_character mode, or None for free_pick.

    def _max_kit(self) -> int:
        return 6 * bool(self.options.lock_buttons) + bool(self.options.lock_super)

    def _kit(self, state: CollectionState, cid: Optional[int]) -> int:
        kit = 0

        if self.options.lock_buttons:
            kit += sum(1 for b in ids.BUTTONS if state.has(b, self.player))

        if self.options.lock_super:
            kit += state.has(ids.SUPER_ITEM if cid is None else ids.super_item(cid), self.player)

        return kit

    def _required_kit(self, fight: int) -> int:
        """Kit pieces logic expects before arcade fight `fight` (1-based): none at fight 1, scale% of all at 12."""
        share = self.options.fight_requirement_scale.value / 100 * (fight - 1) / (ids.ARCADE_FIGHTS - 1)
        return math.ceil(round(self._max_kit() * share, 6))

    def _has_punch_and_kick(self, state: CollectionState) -> bool:
        if not self.options.lock_buttons:
            return True

        return state.has_any(ids.PUNCHES, self.player) and state.has_any(ids.KICKS, self.player)

    def _fight_rule(self, fight: int, cid: Optional[int], character: Optional[int] = None
                    ) -> Callable[[CollectionState], bool]:
        """Reaching and winning arcade fight `fight`. `character`: a specific character must be unlocked."""
        required = self._required_kit(fight)
        need_char = character if character is not None else cid
        locked = self.characters_locked

        def rule(state: CollectionState) -> bool:
            if locked and need_char is not None and not state.has(ids.character_item(need_char), self.player):
                return False

            if fight >= 3 and not self._has_punch_and_kick(state):
                return False

            return self._kit(state, cid) >= required

        return rule

    # ---- Regions and locations ----

    def _add(self, region: Region, name: str, rule: Callable[[CollectionState], bool]) -> None:
        location = SSF2TLocation(self.player, name, ids.LOCATION_TABLE[name], region)
        location.access_rule = rule
        region.locations.append(location)

    def create_regions(self) -> None:
        menu = Region("Menu", self.player, self.multiworld)
        arcade = Region("Arcade", self.player, self.multiworld)
        menu.connect(arcade)
        self.multiworld.regions += [menu, arcade]

        if self.per_character:
            for cid in self.characters:
                for n in range(1, ids.ARCADE_FIGHTS + 1):
                    self._add(arcade, ids.char_fight_location(cid, n), self._fight_rule(n, cid))

                if self.options.include_perfect_checks:
                    self._add(arcade, ids.char_perfect_location(cid), self._fight_rule(1, cid))

                self._add(arcade, ids.char_clear_location(cid), self._fight_rule(ids.ARCADE_FIGHTS, cid))
            return

        for n in range(1, ids.ARCADE_FIGHTS + 1):
            self._add(arcade, ids.fight_location(n), self._fight_rule(n, None))

            if self.options.include_round_checks:
                self._add(arcade, ids.round_location(n), self._fight_rule(n, None))

        if self.options.include_perfect_checks:
            for tier, (low, _) in enumerate(ids.PERFECT_TIERS):
                self._add(arcade, ids.perfect_location(tier), self._fight_rule(low, None))

        for cid in self.characters:
            self._add(arcade, ids.clear_location(cid), self._fight_rule(ids.ARCADE_FIGHTS, None, character=cid))

    # ---- Items ----

    def create_item(self, name: str) -> SSF2TItem:
        if name == ids.FILLER or name in ids.REWARDS:
            classification = ItemClassification.filler
        elif name in ids.TRAPS:
            classification = ItemClassification.trap
        else:
            classification = ItemClassification.progression

        return SSF2TItem(name, classification, ids.ITEM_TABLE[name], self.player)

    def get_filler_item_name(self) -> str:
        return pick_reward(self)

    def _starting_button(self) -> str:
        choice = self.options.starting_button.value

        if choice == self.options.starting_button.option_random_heavy:
            return self.random.choice(["Heavy Punch", "Heavy Kick"])

        if choice == self.options.starting_button.option_random:
            return self.random.choice(ids.BUTTONS)

        return ids.BUTTONS[choice - 1]

    def _place_early_buttons(self, start_button: str) -> None:
        count = self.options.early_buttons.value

        if count <= 0:
            return

        other_kind = ids.KICKS if start_button in ids.PUNCHES else ids.PUNCHES
        first = self.random.choice(other_kind)
        rest = [b for b in ids.BUTTONS if b not in (start_button, first)]
        self.random.shuffle(rest)

        for button in [first] + rest[: count - 1]:
            self.multiworld.local_early_items[self.player][button] = 1

    def create_items(self) -> None:
        precollected: list[str] = []
        pool: list[str] = []
        # Moved to the starting inventory, in this order, when there are more items than locations
        spillable: list[str] = []

        if self.options.lock_super:
            supers = [ids.super_item(c) for c in self.characters] if self.per_character else [ids.SUPER_ITEM]
            pool += supers
            spillable += supers

        if self.characters_locked:
            for cid in self.characters:
                name = ids.character_item(cid)

                if cid in self.starting_characters:
                    precollected.append(name)
                else:
                    pool.append(name)
                    spillable.append(name)

        if self.options.lock_buttons:
            start_button = self._starting_button()
            precollected.append(start_button)
            buttons = [b for b in ids.BUTTONS if b != start_button]
            pool += buttons
            spillable += buttons
            self._place_early_buttons(start_button)

        location_count = len(self.multiworld.get_unfilled_locations(self.player))

        while len(pool) > location_count and spillable:
            item = spillable.pop(0)
            pool.remove(item)
            precollected.append(item)
            self.overflow_items.append(item)

        for name in precollected:
            self.multiworld.push_precollected(self.create_item(name))

        self.multiworld.itempool += [self.create_item(name) for name in pool]
        self.multiworld.itempool += [self.create_item(filler_or_trap(self))
                                    for _ in range(location_count - len(pool))]

    def set_rules(self) -> None:
        clear_rules = [self._fight_rule(ids.ARCADE_FIGHTS, cid if self.per_character else None, character=cid)
                       for cid in self.characters]
        needed = self.goal_characters

        self.multiworld.completion_condition[self.player] = lambda state: (
            sum(1 for rule in clear_rules if rule(state)) >= needed
        )

    def fill_slot_data(self) -> dict[str, Any]:
        return {
            "protocol": PROTOCOL_VERSION,
            "character_mode": "per_character" if self.per_character else "free_pick",
            "lock_buttons": int(bool(self.options.lock_buttons)),
            "lock_characters": int(self.characters_locked),
            "lock_super": int(bool(self.options.lock_super)),
            "characters": self.characters,
            "goal_characters": self.goal_characters,
            "death_link": int(bool(self.options.death_link)),
            **trap_slot_data(self.options),
        }
