from dataclasses import dataclass

from Options import Choice, DeathLink, DefaultOnToggle, OptionGroup, OptionSet, PerGameCommonOptions, Range, Toggle

from .common.traps import (TRAP_OPTIONS, Gifting, ReceiveTraps, RewardWeights, SendTraps, SendTrapsTrapLink, TrapLink,
                           TrapPercentage, TrapWeights)
from .ids import CHARACTERS


class CharacterMode(Choice):
    """free_pick: one arcade run with any unlocked character earns the checks, and Super Combo is one shared item.
    per_character: every included character has their own arcade checks and their own Super Combo item.
    Much longer: meant for playing arcade with several characters."""

    display_name = "Character Mode"
    option_free_pick = 0
    option_per_character = 1
    default = 0


class LockCharacters(DefaultOnToggle):
    """(free_pick mode) Start with only some characters (see Starting Characters) and find the rest as items.
    per_character mode always locks characters."""

    display_name = "Lock Characters"


class IncludedCharacters(OptionSet):
    """Characters in the game: the ones that can be unlocked, and that have a clear check
    ("Clear with ..." in free_pick, their own checks in per_character)."""

    display_name = "Included Characters"
    valid_keys = sorted(CHARACTERS.values())
    default = sorted(CHARACTERS.values())


class StartingCharacters(Range):
    """How many of the included characters you start with, picked at random. The rest are items."""

    display_name = "Starting Characters"
    range_start = 1
    range_end = 18
    default = 1


class LockButtons(DefaultOnToggle):
    """Attack buttons are items. When off, all six buttons work from the start."""

    display_name = "Lock Buttons"


class StartingButton(Choice):
    """The attack button you start with. The other five are items.
    random_heavy (default) picks Heavy Punch or Heavy Kick, so early fights don't drag on with weak hits."""

    display_name = "Starting Button"
    option_random_heavy = 7
    option_random = 0
    option_light_punch = 1
    option_medium_punch = 2
    option_heavy_punch = 3
    option_light_kick = 4
    option_medium_kick = 5
    option_heavy_kick = 6
    default = 7


class EarlyButtons(Range):
    """How many extra attack buttons are placed early in your own world, so the first fights aren't one-button.
    The first one is of the other kind than the starting button (a kick for a punch)."""

    display_name = "Early Buttons"
    range_start = 0
    range_end = 5
    default = 2


class LockSuper(DefaultOnToggle):
    """Super Combos are items (one shared item in free_pick, one per character in per_character).
    Until you have it, your super meter stops just short of full."""

    display_name = "Lock Super Combo"


class IncludeRoundChecks(DefaultOnToggle):
    """(free_pick mode) A check for winning a round in each of the 8 arcade fights."""

    display_name = "Include Round Checks"


class IncludePerfectChecks(DefaultOnToggle):
    """Checks for winning a round without taking damage: two in free_pick (fights 1-4 and 5-8),
    one per character in per_character."""

    display_name = "Include Perfect Checks"


class GoalCharacters(Range):
    """How many different characters must clear arcade (beat the final boss of fight 8 and see the ending).
    Capped at the number of included characters."""

    display_name = "Goal Characters"
    range_start = 1
    range_end = 18
    default = 1


class FightRequirementScale(Range):
    """How much of your kit (buttons and Super Combo) logic makes sure you have before the later arcade fights,
    in percent of the whole kit by the final fight. Lower is harder."""

    display_name = "Fight Requirement Scale"
    range_start = 0
    range_end = 100
    default = 85


@dataclass
class SFA2Options(PerGameCommonOptions):
    character_mode: CharacterMode
    lock_characters: LockCharacters
    included_characters: IncludedCharacters
    starting_characters: StartingCharacters
    lock_buttons: LockButtons
    starting_button: StartingButton
    early_buttons: EarlyButtons
    lock_super: LockSuper
    include_round_checks: IncludeRoundChecks
    include_perfect_checks: IncludePerfectChecks
    goal_characters: GoalCharacters
    fight_requirement_scale: FightRequirementScale
    death_link: DeathLink
    reward_weights: RewardWeights
    trap_percentage: TrapPercentage
    trap_weights: TrapWeights
    send_traps: SendTraps
    send_traps_traplink: SendTrapsTrapLink
    receive_traps: ReceiveTraps
    trap_link: TrapLink
    gifting: Gifting


option_groups = [
    OptionGroup("Characters", [CharacterMode, LockCharacters, IncludedCharacters, StartingCharacters]),
    OptionGroup("Locks", [LockButtons, StartingButton, EarlyButtons, LockSuper]),
    OptionGroup("Checks and goal", [IncludeRoundChecks, IncludePerfectChecks, GoalCharacters, FightRequirementScale]),
    OptionGroup("Multiworld", [DeathLink, *TRAP_OPTIONS]),
]
