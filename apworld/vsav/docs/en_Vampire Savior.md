# Vampire Savior

## What does randomization do to this game?

You play arcade mode in Fightcade's FBNeo with a Lua script (the FBNeo-AP bridge). Your attack buttons,
characters and Special Stock are items: locked buttons do nothing, locked characters can't be picked on the
select screen, and without Special Stock your meter never fills a stock (no EX specials, no ES moves).

## What are the checks?

Vampire Savior has no separate rounds (each fighter has two health bars in one fight), so only fights count:

- free_pick: winning each of the 7 arcade fights, and clearing arcade (reaching the ending) with each character.
- per_character: each character's 7 arcade fights and an arcade clear.

## What is the goal?

Clear arcade with a set number of different characters (Goal Characters).

## What does another world's item look like?

The game shows a notice at the bottom of the screen when you get an item or complete a check.
