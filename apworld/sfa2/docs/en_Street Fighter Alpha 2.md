# Street Fighter Alpha 2

## What does randomization do to this game?

You play arcade mode in Fightcade's FBNeo with a Lua script (the FBNeo-AP bridge). Your attack buttons,
characters and Super Combo are items: locked buttons do nothing, locked characters can't be picked on the
select screen, and without Super Combo your super meter stays below level 1 (no supers, no custom combos).

## What are the checks?

- free_pick: winning each of the 8 arcade fights, a round in each fight, perfect rounds (two tiers),
  and clearing arcade (beating the final boss and reaching the ending) with each character.
- per_character: each character's 8 arcade fights, a perfect round and an arcade clear.

A hidden extra fight (Akuma cutting in before the final boss) counts as fight 8; the clear only comes with
the ending.

## What is the goal?

Clear arcade with a set number of different characters (Goal Characters).

## What does another world's item look like?

The game shows a notice at the bottom of the screen when you get an item or complete a check.
