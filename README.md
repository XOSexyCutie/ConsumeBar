# ConsumeBar

**A consumables tracker you can click.** ConsumeBar puts a row of your flasks, elixirs, food, drinks and weapon oils at the top of the screen. You can see at a glance what's up, what's missing and what's still in your bags. Click a missing one to use it.

Built for **WoW Forever**, where WeakAuras no longer work. It uses Forever's own item and buff IDs and its consumable stacking rules, and has a default list for every class and role.

---

## How it works

- **Bright icon:** the buff (or weapon enchant) is up. The time left shows under it, and turns orange in the last 5 minutes.
- **Half faded:** missing, but you have one in your bags. **Click it to use it.** Weapon slots apply the stone or oil straight to your main hand or off hand.
- **Nearly invisible:** missing, and none in your bags.
- The number in the corner is how many you have.
- Hover an icon to see every item in that slot, how many of each you have, and which one a click will use.

## Default lists

Each slot is one buff, with its items listed best first. Clicking uses the best one you have. The lists follow the level-60 Wowhead guides for WoW Forever:

- **Elixirs only conflict when they give the same stat.** So there's a slot per stat: Strength (Juju Power, Elixir of the Grizzly, Greater Strength), Agility (Mongoose, Greater Agility, ...), Attack Power (Juju Might, Winterfall Firewater), Spell Power, Intellect, Spirit, Mana Regen, Health, Armor.
- **One flask.** Every list has a Flask slot. The Mount Hyjal flasks aren't in the game yet, so the lists use the old-world flasks (Flask of the Titans at least).
- **Food, Dragonbreath Chili and drinks:** one Well Fed buff, with Chili and the stamina or spirit drinks on top.
- **One Blasted Lands buff** (R.O.I.D.S., Ground Scorpok Assay, Cerebral Cortex Compound, ...).
- **Battle Shout** for warriors: click casts your highest rank.
- **Weapons:** sharpening stones and weightstones (each hand gets the one its weapon takes: sharpening stones on blades, weightstones on maces, staves and fist weapons), wizard and mana oils, Shadow Oil for Ret and Enhancement, poisons for rogues, firestones for warlocks and imbue scrolls for mages.

| Class | Roles (first one is the default) |
|---|---|
| Warrior | melee, tank |
| Rogue | agile |
| Hunter | hunter |
| Mage, Warlock | caster |
| Priest | healer, caster |
| Druid | healer, caster, tank, agile |
| Paladin | healer, hybrid (Ret), tank |
| Shaman | healer, caster, hybrid (Enhancement) |

Switch with `/cbar role <role>`.

## Make it yours

- **Add an item:** pick it up and drop it on the **+** that shows next to the bar.
- **Remove a slot:** Ctrl-right-click it.
- **Move a slot left:** Ctrl-left-click it.
- **Move the bar:** `/cbar unlock`, drag the blue strip, then `/cbar lock`.

## Commands

| Command | What it does |
|---|---|
| `/cbar` | Help and your current role |
| `/cbar role <role>` | Load that role's list (replaces your edits) |
| `/cbar reset` | Back to your role's default list |
| `/cbar unlock` / `/cbar lock` | Move the bar |
| `/cbar scale <0.5-2>` | Size of the bar |
| `/cbar warn <minutes>` | When the timer turns orange (default 5) |
| `/cbar show always\|group\|raid\|instance` | When the bar shows |
| `/cbar hideempty` | Hide slots you have none of (toggle) |
| `/cbar list` | Every slot and its items |
| `/cbar kind <n> buff\|food\|mh\|oh` | What a slot you added checks for |

`/consumebar` works too.

## Good to know

- **In combat**, WoW Forever hides buff details from addons. The bar keeps what it saw before the pull and keeps counting the timers down. Clicking still works, but changes to the bar wait until the fight ends.
- **Buffs it doesn't know yet:** when you click a slot, ConsumeBar watches which buff appears and remembers it for that item (for food, the Well Fed buff after eating). So a consumable with an unknown buff ID only needs to be used once from the bar.
- Settings and lists are saved per character. What it learns about buffs is shared account-wide.

## License

MIT
