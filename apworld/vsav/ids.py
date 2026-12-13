"""Names and IDs for Vampire Savior (FBNeo rom "vsav"). Fight checks only: no rounds in this game.

IDs are fixed: never renumber a released item or location.
"""

GAME = "Vampire Savior"
ROM = "vsav"

from .common.traps import NOTHING, REWARD_ID_OFFSET, REWARDS, TRAP_ID_OFFSET, TRAPS

ID_BASE = 4_730_000

ARCADE_FIGHTS = 7

# Character ids as the game stores them (lua/profiles/vsav.lua)
CHARACTERS: dict[int, str] = {
    0x00: "B.B. Hood", 0x01: "Demitri", 0x02: "Jon Talbain", 0x03: "Victor",
    0x04: "Lord Raptor", 0x05: "Morrigan", 0x06: "Anakaris", 0x07: "Felicia",
    0x08: "Bishamon", 0x09: "Rikuo", 0x0A: "Sasquatch", 0x0C: "Q-Bee",
    0x0D: "Hsien-Ko", 0x0E: "Lilith", 0x0F: "Jedah",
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

SUPER_ITEM = "Special Stock"  # EX specials and ES moves
FILLER = NOTHING



def character_item(cid: int) -> str:
    return CHARACTERS[cid]


def super_item(cid: int) -> str:
    return f"Special Stock ({CHARACTERS[cid]})"


# ---- free_pick locations ----

def fight_location(n: int) -> str:
    return f"Arcade Fight {n}"






def clear_location(cid: int) -> str:
    return f"Clear with {CHARACTERS[cid]}"


# ---- per_character locations ----

def char_fight_location(cid: int, n: int) -> str:
    return f"{CHARACTERS[cid]} - Arcade Fight {n}"




def char_clear_location(cid: int) -> str:
    return f"{CHARACTERS[cid]} - Arcade Clear"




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
for cid in CHARACTERS:
    LOCATION_TABLE[clear_location(cid)] = ID_BASE + 1300 + cid
for cid in CHARACTERS:
    base = ID_BASE + 2000 + cid * 20
    for n in range(1, ARCADE_FIGHTS + 1):
        LOCATION_TABLE[char_fight_location(cid, n)] = base + n
    LOCATION_TABLE[char_clear_location(cid)] = base + 16
