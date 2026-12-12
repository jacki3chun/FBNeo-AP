"""Builds every game's apworld into dist/<world>.apworld.

Each apworld gets: its own folder (apworld/<world>), the shared code (apworld/common -> <world>/common),
and the Lua bridge with only its own profile (lua/ -> <world>/lua). Usage: build_apworld.py [world ...]
"""

import pathlib
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
APWORLDS = ROOT / "apworld"
COMMON = APWORLDS / "common"
LUA = ROOT / "lua"
DIST = ROOT / "dist"


def files(folder: pathlib.Path):
    for path in sorted(folder.rglob("*")):
        if path.is_file() and "__pycache__" not in path.parts and path.suffix != ".pyc":
            yield path


def build(world: str) -> pathlib.Path:
    src = APWORLDS / world
    rom = world  # the apworld folder is named after the FBNeo rom
    out = DIST / f"{world}.apworld"
    DIST.mkdir(exist_ok=True)

    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for path in files(src):
            z.write(path, pathlib.Path(world) / path.relative_to(src))

        for path in files(COMMON):
            z.write(path, pathlib.Path(world) / "common" / path.relative_to(COMMON))

        for rel in ["ap_bridge.lua", "ap/bridge.lua", f"profiles/{rom}.lua"]:
            z.write(LUA / rel, pathlib.Path(world) / "lua" / rel)

    return out


def main() -> None:
    worlds = sys.argv[1:] or [p.name for p in APWORLDS.iterdir()
                              if p.is_dir() and p.name != "common" and (p / "__init__.py").exists()]

    for world in worlds:
        print(f"Wrote {build(world)}")


if __name__ == "__main__":
    main()
