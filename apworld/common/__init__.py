"""Code shared by every FBNeo-AP apworld. tools/build_apworld.py copies this package into each game's
apworld as `<world>/common`; nothing here may import from a specific game."""

PROTOCOL_VERSION = 1  # session.txt / events.txt format shared with lua/ap/bridge.lua
