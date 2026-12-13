"""Traps, gifts and TrapLink, the same for every FBNeo-AP game (modelled on 3SX-AP).

Every effect here works through the shared Lua bridge (health, meter and inputs), so no game needs its own code.
Item IDs: ID_BASE + TRAP_ID_OFFSET + index, in TRAPS order. Never reorder or renumber a released trap.
"""

from Options import Choice, DefaultOnToggle, OptionDict, OptionError, Range, Toggle

# Trap item name -> the key the bridge knows (effects.txt)
TRAPS = {
    "Hit Trap": "hit",
    "Meter Drain": "drain",
    "Button Jam": "jam",
    "Reversed Controls": "reverse",
}
TRAP_ID_OFFSET = 100
# Filler rewards: item name -> the key the bridge knows. Item IDs: ID_BASE + REWARD_ID_OFFSET + index, in this order.
REWARDS = {
    "Health Boost": "heal",
    "Meter Boost": "charge",
    "CPU Hit": "cpu_hit",
    "CPU Meter Drain": "cpu_drain",
}
REWARD_ID_OFFSET = 120
NOTHING = "Training Session"  # the old filler: does nothing
TRAP_TEXT = {
    "hit": "lose 10% of your life",
    "drain": "your meter is emptied",
    "jam": "one of your buttons stops working for 20 s",
    "reverse": "left and right are swapped for 15 s",
}

# Gifting API, data version 3. Received gifts with these traits become an effect; anything else is sent back.
GIFT_DATA_VERSION = 3
GIFT_TRAITS = {
    "heal": ["Heal", "Life", "Food", "Drink", "Cure"],
    "charge": ["Energy", "Mana"],
    "trap": ["Trap", "Bomb", "Slowness"],
}
TRAIT_TO_EFFECT = {trait: effect for effect, traits in GIFT_TRAITS.items() for trait in traits}
# Traps sent to other players (send_traps): gift name and traits; the receiving game decides the effect
TRAP_GIFTS = [
    ("Hadoken Trap", [("Trap", 1.0), ("Fire", 1.0), ("Damage", 1.0)]),
    ("Dizzy Trap", [("Trap", 1.0), ("Stun", 1.0)]),
    ("Sonic Boom Trap", [("Trap", 1.0), ("Damage", 1.0)]),
]
TRAP_TRAITS = {"Trap"}
# Gifts sent for doing well
GIFTS_SENT = {
    "perfect": ("Fighter's Tonic", [("Heal", 1.0), ("Drink", 1.0)]),
    "clear": ("Champion's Tonic", [("Heal", 1.0), ("Energy", 1.0), ("Drink", 1.0)]),
}
# Common trap names sent over TrapLink (a game links a name it knows and drops the rest)
TRAP_LINK_SENT = ["Damage Trap", "Reverse Trap", "Stun Trap", "Freeze Trap"]
# Other games' TrapLink names that map to one of ours
TRAPLINK_NAMES = {
    "hit": ["damage", "bomb", "hit", "fire", "ice", "poison", "spike", "stun", "freeze", "paralyze"],
    "drain": ["drain", "meter", "mana", "energy", "power"],
    "jam": ["jam", "disable", "lock", "button", "fumble", "slow"],
    "reverse": ["reverse", "reversal", "confus", "invert", "mirror"],
}
# Safety cap on traps you send: a bug or a loop can't flood the others
TRAP_SEND_LIMIT = 6
TRAP_SEND_WINDOW = 60.0


class TrapPercentage(Range):
    """Percentage of your own filler items replaced with traps that hit you. 0 by default: traps are for the other
    players (see Send Traps). Raise it if you want to be sabotaged too."""

    display_name = "Trap Percentage"
    range_start = 0
    range_end = 100
    default = 0


class TrapWeights(OptionDict):
    """How often each trap appears, relative to the others. 0 removes a trap. Also used for trap gifts and TrapLink
    traps whose name doesn't match one of ours."""

    display_name = "Trap Weights"
    valid_keys = list(TRAPS)
    default = {"Hit Trap": 40, "Meter Drain": 25, "Button Jam": 20, "Reversed Controls": 15}

    def verify_keys(self) -> None:
        super().verify_keys()

        for name, weight in self.value.items():
            if not isinstance(weight, int) or weight < 0:
                raise OptionError(f"Trap weight for {name} must be a whole number of 0 or more")


class RewardWeights(OptionDict):
    """Your filler items are rewards that help in your next fights. How often each appears, relative to the others;
    0 removes one. Health Boost: +30% life once you've lost that much. Meter Boost: super meter filled (Vampire
    Savior: one more Special Stock). CPU Hit: the CPU loses 15% life. CPU Meter Drain: the CPU's meter is emptied
    once it has some. Training Session does nothing."""

    display_name = "Reward Weights"
    valid_keys = [*REWARDS, NOTHING]
    default = {"Health Boost": 30, "Meter Boost": 25, "CPU Hit": 25, "CPU Meter Drain": 20, NOTHING: 0}

    def verify_keys(self) -> None:
        super().verify_keys()

        for name, weight in self.value.items():
            if not isinstance(weight, int) or weight < 0:
                raise OptionError(f"Reward weight for {name} must be a whole number of 0 or more")


class SendTraps(Choice):
    """Sabotage the other players: a trap goes to every player with TrapLink on (see Send Traps over TrapLink) and,
    as a gift, to a random player whose game accepts trap gifts.
    on_setback: when you lose a round (Vampire Savior: a fight).
    on_success: when you win a round with a perfect (Vampire Savior: when you win a fight).
    off: never. At most 6 a minute."""

    display_name = "Send Traps"
    option_on_setback = 0
    option_on_success = 1
    option_off = 2
    default = 0


class SendTrapsTrapLink(DefaultOnToggle):
    """Send the traps from Send Traps over TrapLink too. Players without TrapLink are never affected."""

    display_name = "Send Traps over TrapLink"


class ReceiveTraps(Toggle):
    """Accept traps from other players: trap gifts and TrapLink traps hit you in your next fight. Off by default:
    trap gifts are sent back and TrapLink traps are ignored. Traps in your own item pool always hit."""

    display_name = "Receive Traps"


class TrapLink(DefaultOnToggle):
    """Take part in TrapLink: trap items you receive are also sent to every other player with TrapLink on, and
    theirs reach you if Receive Traps is on."""

    display_name = "TrapLink"


class Gifting(DefaultOnToggle):
    """Gifting: your perfect rounds and arcade clears send a healing gift to another player, and gifts you receive
    help you (healing restores life, energy fills meter). Trap gifts follow Receive Traps."""

    display_name = "Gifting"


TRAP_OPTIONS = [RewardWeights, TrapPercentage, TrapWeights, SendTraps, SendTrapsTrapLink, ReceiveTraps, TrapLink, Gifting]


def trap_slot_data(options) -> dict:
    return {
        "trap_link": int(bool(options.trap_link)),
        "send_traps": ["on_setback", "on_success", "off"][options.send_traps.value],
        "send_traps_traplink": int(bool(options.send_traps_traplink)),
        "receive_traps": int(bool(options.receive_traps)),
        "gifting": int(bool(options.gifting)),
        "trap_weights": {TRAPS[n]: w for n, w in options.trap_weights.value.items()},
    }


def pick_reward(world) -> str:
    weights = {name: w for name, w in world.options.reward_weights.value.items() if w > 0}
    return world.random.choices(list(weights), list(weights.values()))[0] if weights else NOTHING


def filler_or_trap(world) -> str:
    weights = {name: w for name, w in world.options.trap_weights.value.items() if w > 0}

    if weights and world.random.randrange(100) < world.options.trap_percentage.value:
        return world.random.choices(list(weights), list(weights.values()))[0]

    return pick_reward(world)
