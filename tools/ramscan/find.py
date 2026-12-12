"""Search ramscan snapshots for addresses whose values follow a pattern.

Usage: python find.py <run_dir> <spec> [<spec> ...]
  spec = <snap_no>:<group>   e.g.  7:a 14:b 24:a
Snapshots with the same group letter must have equal byte values; different letters
must differ. Add '+' to require each letter (in order of first use) to be the previous
value + 1 (e.g. a counter): python find.py run 7:a 14:b 24:a --inc
Prints addresses (0xFF0000 based) and their values per snapshot.
"""
import glob
import os
import sys

BASE = 0xFF0000


def load(run_dir):
    snaps = {}
    for path in glob.glob(os.path.join(run_dir, "snap_*.bin")):
        n = int(os.path.basename(path).split("_")[1])
        with open(path, "rb") as f:
            snaps[n] = f.read()
    return snaps


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    inc = "--inc" in sys.argv
    run_dir, specs = args[0], [(int(s.split(":")[0]), s.split(":")[1]) for s in args[1:]]
    snaps = load(run_dir)
    order = []
    for _, g in specs:
        if g not in order:
            order.append(g)
    hits = []
    for off in range(len(snaps[specs[0][0]])):
        vals = {}
        ok = True
        for n, g in specs:
            v = snaps[n][off]
            if g in vals and vals[g] != v:
                ok = False
                break
            vals.setdefault(g, v)
        if not ok or len(set(vals.values())) != len(vals):
            continue
        if inc and any(vals[order[i + 1]] != vals[order[i]] + 1 for i in range(len(order) - 1)):
            continue
        hits.append(off)
    print(f"{len(hits)} hits")
    for off in hits[:60]:
        row = " ".join(f"{snaps[n][off]:02X}" for n, _ in specs)
        print(f"0x{BASE + off:06X}: {row}")


if __name__ == "__main__":
    main()
