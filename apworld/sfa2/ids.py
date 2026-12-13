"""Names and IDs for Street Fighter Alpha 2 (FBNeo rom "sfa2").

IDs are fixed: never renumber a released item or location.
"""

GAME = "Street Fighter Alpha 2"
ROM = "sfa2"

from .common.traps import NOTHING, REWARD_ID_OFFSET, REWARDS, TRAP_ID_OFFSET, TRAPS

ID_BASE = 4_720_000

ARCADE_FIGHTS = 8

# Character ids as the game stores them (lua/profiles/sfa2.lua)
CHARACTERS: dict[int, str] = {
    0x00: "Ryu", 0x01: "Ken", 0x02: "Akuma", 0x03: "Charlie",
    0x04: "Chun-Li", 0x05: "Adon", 0x06: "Sodom", 0x07: "Guy",
    0x08: "Birdie", 0x09: "Rose", 0x0A: "M.Bison", 0x0B: "Sagat",
    0x0C: "Dan", 0x0D: "Sakura", 0x0E: "Rolento", 0x0F: "Dhalsim",
    0x10: "Zangief", 0x11: "Gen",
}
CHARACTER_IDS = {name: cid for cid, name in CHARACTERS.items()}

# Button items and the codes the bridge uses
BUTTON_CODES = {
    "Light Punch": "LP", "Medium Punch": "MP", "Heavy Punch": "HP",
    "Light Kick": "LK", "Medium Kick": "MK", "Heavy Kick": "HK",
}
BUTTONS = list(BUTTON_CODES)
PUNCHES = BUTTONS[:3]
KICKS = BUTTONS[3:]

SUPER_ITEM = "Super Combo"
FILLER = NOTHING

PERFECT_TIERS = [(1, 4), (5, 8)]


def character_item(cid: int) -> str:
    return CHARACTERS[cid]


def super_item(cid: int) -> str:
    return f"Super Combo ({CHARACTERS[cid]})"


# ---- free_pick locations ----

def fight_location(n: int) -> str:
    return f"Arcade Fight {n}"


def round_location(n: int) -> str:
    return f"Arcade Fight {n} - Round Win"


def perfect_location(tier: int) -> str:
    low, high = PERFECT_TIERS[tier]
    return f"Perfect Round - Fights {low}-{high}"


def clear_location(cid: int) -> str:
    return f"Clear with {CHARACTERS[cid]}"


# ---- per_character locations ----

def char_fight_location(cid: int, n: int) -> str:
    return f"{CHARACTERS[cid]} - Arcade Fight {n}"


def char_perfect_location(cid: int) -> str:
    return f"{CHARACTERS[cid]} - Perfect Round"


def char_clear_location(cid: int) -> str:
    return f"{CHARACTERS[cid]} - Arcade Clear"


def perfect_tier(fight: int) -> int:
    for tier, (low, high) in enumerate(PERFECT_TIERS):
        if low <= fight <= high:
            return tier
    return len(PERFECT_TIERS) - 1


ITEM_TABLE: dict[str, int] = {}
for i, name in enumerate(BUTTONS):
    ITEM_TABLE[name] = ID_BASE + 1 + i
for cid in CHARACTERS:
    ITEM_TABLE[character_item(cid)] = ID_BASE + 20 + cid
ITEM_TABLE[SUPER_ITEM] = ID_BASE + 40
for cid in CHARACTERS:
    ITEM_TABLE[super_item(cid)] = ID_BASE + 50 + cid  # cid < 0x20
ITEM_TABLE[FILLER] = ID_BASE + 99
for i, name in enumerate(TRAPS):
    ITEM_TABLE[name] = ID_BASE + TRAP_ID_OFFSET + i
for i, name in enumerate(REWARDS):
    ITEM_TABLE[name] = ID_BASE + REWARD_ID_OFFSET + i

LOCATION_TABLE: dict[str, int] = {}
for n in range(1, ARCADE_FIGHTS + 1):
    LOCATION_TABLE[fight_location(n)] = ID_BASE + 1000 + n
    LOCATION_TABLE[round_location(n)] = ID_BASE + 1100 + n
for tier in range(len(PERFECT_TIERS)):
    LOCATION_TABLE[perfect_location(tier)] = ID_BASE + 1200 + tier
for cid in CHARACTERS:
    LOCATION_TABLE[clear_location(cid)] = ID_BASE + 1300 + cid
for cid in CHARACTERS:
    base = ID_BASE + 2000 + cid * 20
    for n in range(1, ARCADE_FIGHTS + 1):
        LOCATION_TABLE[char_fight_location(cid, n)] = base + n
    LOCATION_TABLE[char_perfect_location(cid)] = base + 15
    LOCATION_TABLE[char_clear_location(cid)] = base + 16
