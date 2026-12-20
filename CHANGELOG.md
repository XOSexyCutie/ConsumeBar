# ConsumeBar Changelog

## 1.0.5

- Fixed: the stack count on the Main hand and Off hand slots now counts only the stones that fit that hand's weapon (4 Dense Sharpening Stones and 4 Dense Weightstones with a sword and a fist weapon show 4 on each, not 8).

## 1.0.4

- The Main hand and Off hand slots now each pick the stone that fits the weapon in that hand: sharpening stones for swords, axes, daggers and polearms, weightstones for maces, staves and fist weapons. A sword main hand and a fist off hand get Dense Sharpening Stone and Dense Weightstone. Elemental Sharpening Stone fits any weapon and still comes first. The slot tooltip greys out stones that don't fit.

## 1.0.3

- Fixed: clicking a consumable while it couldn't be used (e.g. on the global cooldown) could make ConsumeBar "learn" an unrelated buff that showed up at the same moment (Flurry, Enrage, Battle Shout...) as that consumable's buff. The slot then showed as up, with that buff's timer. It now learns only when the item actually left your bags, ignores short buffs and buffs another slot already tracks, and forgets everything it learned in older versions.
- Fixed: a buff that runs out during combat now fades instead of staying bright with no timer.

## 1.0.2

- Warrior tanks get their own list: the warrior melee list with Clam Linguine first for food, a Dragonbreath Chili slot, an Armor slot (Elixir of the Phalanx, then Greater Defense) and no Bogling Root. Load it with `/cbar role tank`.
- Melee DPS lists (warrior melee, rogue and cat druid) get a Dragonbreath Chili slot after food.
- Characters who never edited their list get the new defaults on login; anyone else can reload theirs with `/cbar reset` (this replaces your edits).

## 1.0.1

- Warriors get a Battle Shout slot at the front of every list: click casts your highest rank, the timer shows anyone's Battle Shout on you and turns orange in the last 30 seconds. Characters with an edited list get it added once (Ctrl-right-click removes it for good).

## 1.0.0

First release.

- A clickable bar of consumables at the top of the screen: bright = buff up (with time left), half faded = missing but in your bags (click to use), nearly invisible = none in your bags.
- Default lists for every class and role, following the level-60 Wowhead guides for WoW Forever: one slot per elixir stat, a flask, food, Dragonbreath Chili, drinks, Blasted Lands buffs and weapon stones/oils/poisons.
- Uses WoW Forever's own item and buff IDs. Buffs it doesn't know are learned the first time you use the item from the bar.
- Add items by dropping them on the +, remove slots with Ctrl-right-click, reorder with Ctrl-left-click.
- Keeps working in combat (Forever hides buff details there): shows the state from before the pull and keeps the timers running.
- Commands: `/cbar` (also `/consumebar`), including `role`, `reset`, `lock`/`unlock`, `scale`, `warn`, `show`, `hideempty`, `list` and `kind`.
