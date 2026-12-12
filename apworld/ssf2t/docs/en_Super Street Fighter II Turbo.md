# Super Street Fighter II Turbo

## What does randomization do to this game?

You play arcade mode in Fightcade's FBNeo with a Lua script (the FBNeo-AP bridge). Your attack buttons,
characters and Super Combo are items: locked buttons do nothing, locked characters can't be picked on the
select screen, and without Super Combo your super meter stops just short of full.

## What are the checks?

- free_pick: winning each of the 12 arcade fights, a round in each fight, perfect rounds (three tiers),
  and clearing arcade (beating M.Bison) with each character.
- per_character: each character's 12 arcade fights, a perfect round and an arcade clear.

## What is the goal?

Clear arcade with a set number of different characters (Goal Characters).

## What does another world's item look like?

The game shows a notice at the bottom of the screen when you get an item or complete a check.
