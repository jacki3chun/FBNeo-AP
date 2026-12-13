"""Finds bytes in a player block that mark a special move: see spike_specials.lua. Usage: specials.py <bin> [block]"""
import sys
from collections import defaultdict

path = sys.argv[1]
BLOCK = int(sys.argv[2], 0) if len(sys.argv) > 2 else 0x400
NAMES = {0: "idle", 1: "normal", 2: "hadoken", 3: "shoryuken", 4: "tatsu"}
data = open(path, "rb").read()
frames = [(data[i], data[i + 1:i + 1 + BLOCK]) for i in range(0, len(data) - BLOCK, BLOCK + 1)]

# windows: consecutive runs of the same phase
windows = []
for n, (ph, blk) in enumerate(frames):
    if not windows or windows[-1][0] != ph:
        windows.append([ph, []])
    windows[-1][1].append(blk)

results = []
for off in range(BLOCK):
    base = {b[off] for ph, ws in windows if ph in (0, 1) for b in ws}
    per_move = {}
    ok = True
    for move in (2, 3, 4):
        seen = []
        for ph, ws in windows:
            if ph == move:
                new = {b[off] for b in ws} - base
                seen.append(new)
        hits = [s for s in seen if s]
        if len(hits) < 2:  # must show up in at least 2 of the 3 attempts
            ok = False
            break
        common = set.intersection(*hits)
        if not common:
            ok = False
            break
        per_move[move] = common
    if ok:
        distinct = len({frozenset(v) for v in per_move.values()}) == 3
        results.append((not distinct, off, per_move, sorted(base)[:12]))

for nd, off, per_move, base in sorted(results)[:30]:
    moves = "  ".join(f"{NAMES[m]}={sorted(hex(x) for x in v)[:4]}" for m, v in per_move.items())
    print(f"+0x{off:03X} {'distinct' if not nd else 'same    '} {moves}   idle/normal values: {[hex(b) for b in base]}")
