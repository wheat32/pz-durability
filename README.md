<p align="center"><img src="art/icon.png" width="128" alt="Durable Gear icon: a shield with a cog in front of a crossed wrench and hammer"></p>

# Durable Gear

A Project Zomboid (Build 42) mod that makes tools, weapons, clothing and armor last longer, and longer still as your Maintenance skill grows. Its mod id is `DurableTools`, from when it only covered tools.

- **Everyone:** gear lasts twice as long by default.
- **Maintenance:** each level adds another 5% of life on top, so Maintenance 10 gives a further 1.5×. This stacks with the game's own Maintenance bonus.
- **Infinite durability:** an optional checkbox that stops tools and worn gear wearing out at all.
- Works for crafting, building, combat, chopping, digging, foraging and smashing. Head condition and sharpness last longer too.
- **Clothing and armor:** shoes, helmets and other worn gear lose condition more slowly too. Attacks that get through to you tear clothing exactly as in vanilla.
- **Fewer holes from blocked attacks:** when your clothing stops a zombie's attack, it tears less often, by the same multiplier and Maintenance bonus, and never with infinite durability.
- **Other mods' gear:** some mods wear things down with their own code, which the multiplier alone can't reach. These are covered too:
  - vehicle armor on KI5's vehicles, through [that DAMN Library](https://steamcommunity.com/sharedfiles/filedetails/?id=3171167894) (bumpers, window and windshield armor);
  - bullbars, plows and protection from [Standardized Vehicle Upgrades 3](https://steamcommunity.com/sharedfiles/filedetails/?id=3403490889) and [Tsar's Common Library](https://steamcommunity.com/sharedfiles/filedetails/?id=3402491515);
  - the Heavy Duty Plow from [Corpse Plow Attachment](https://steamcommunity.com/sharedfiles/filedetails/?id=3793663684);
  - bags from [Knox Packs](https://steamcommunity.com/sharedfiles/filedetails/?id=3822813865), when that mod's own bag wear is on;
  - the [Timber! Chainsaw](https://steamcommunity.com/sharedfiles/filedetails/?id=3810638546);
  - store-bought lockpicks from [Neat Lockpicking](https://steamcommunity.com/sharedfiles/filedetails/?id=3783535220).
- Firearms, clothing and vehicle armor are included by default and can each be turned off. Generators are never changed.

Requires Build 42.22 or later. Works in single-player and multiplayer.

## Sandbox options

You'll find them under **Durable Gear** in the sandbox settings. You pick them when you create a world. In multiplayer, admins can change them later from the Admin Panel, and the mod picks up the new values within a few seconds.

| Option | Default | What it does |
| --- | --- | --- |
| Infinite Durability | off | Tools and worn gear never lose condition, dull or damage their heads. Overrides the two settings below. Items that are already damaged stay as they are, and clothing still gets holes from attacks. |
| Durability Multiplier | 2.0 | How many times longer tools and worn gear last for everyone, from 0.1 to 10. 1.0 is vanilla; below 1.0 they wear out faster. |
| Maintenance Bonus Per Level (%) | 5 | Extra life for tools and worn gear per Maintenance level. 0 turns it off. |
| Include Firearms | on | Whether guns get the longer durability too. |
| Include Clothing & Armor | on | Whether shoes, helmets, armor, Knox Packs bags and other worn gear get it too. Holes from attacks are left to the next option. |
| Fewer Holes From Blocked Attacks | on | When clothing blocks a zombie's attack but would still tear, the tear becomes less likely (never happens with infinite durability). Attacks that get through always tear. Needs Include Clothing & Armor. |
| Include Vehicle Armor & Plows | on | Whether vehicle armor and plows from the mods listed above last longer too. Only shown when one of those mods is active. |

## How it works

Every time you use a tool, the game rolls a 1-in-N chance to take a point of condition. N comes from the item's `ConditionLowerChanceOneIn` × how heavy the use is, plus the relevant skill and your Maintenance level.

- **The multiplier** raises `ConditionLowerChanceOneIn` on each item definition when the world loads. The same stat drives the sharpness and head-condition rolls, so every kind of wear is covered.
- **Infinite durability** sets that stat to one in a million, and the watcher described next gives back any point that still slips through.
- **The Maintenance bonus** can't live on item definitions, because those are shared by all players. Instead, the mod watches the tools you're using: whatever is in your hands, plus the tools a craft or build keeps. Each time one loses a point, it rolls a chance to give the point back. A refund chance *p* makes a tool last 1 / (1 − *p*) times as long. The chance is tuned so the bonus comes out exact, even though the point that breaks a tool can't be refunded.
- **Clothing and armor** keep their definitions as they are, because a shoe's `ConditionLowerChanceOneIn` also sets how often stomping hurts your foot. The watcher looks at everything you wear instead, and the multiplier and Maintenance bonus both come from refunds (below 1.0, each lost point costs extra). When a garment gets a new hole, the condition it lost is left alone, so damage from attacks stays vanilla. What gets the bonus is the rest of clothing wear: shoes wearing down from stomping, and armor that can't tear (helmets, for example) losing condition when hit.
- **Fewer holes from blocked attacks:** when clothing blocks a zombie's attack, the game may still tear the outermost layer: a hole, some condition, and a ripping sound. That happens in the animation pass of a frame, after every character has updated, and the sound only starts at the player's next update. The mod checks in between (Lua's `OnTick`). If a zombie made the attack, that body part has no wound (in single-player a hit that gets through always wounds it in the same frame), and exactly one spot on one garment tore, it rolls to undo the tear: it removes the hole, gives back the condition and cancels the queued sound, so neither is ever seen or heard. The undo chance is 1 − 1 / (multiplier × Maintenance bonus), so blocked attacks tear half as often at the default 2×, and never with infinite durability.
- **Blocked-attack holes in multiplayer:** the server normally lets the computer of the player a zombie is attacking run that zombie, so the attack, the tear and the rip sound all happen on that player's own computer. A blocked tear stays there, and costs no condition, until the game next sends that player's clothing to the server. So the same check runs on each player's computer for their own character. One thing differs: a hit that gets through is only wounded later, when the server confirms it, so the zombie's own record of whether its attack did damage decides instead. After an undo the player's clothing is sent to the server again, in case it went out in between. The server itself changes nothing here.
- **In multiplayer**, wear is applied on the server, so the bonus runs there too. The server sends restored condition to the player, and clients never roll a second time.
- **Other mods' gear:** each of those mods wears things down through one function of its own, which this mod wraps (`DurableTools/Compat/`). Each lost point is kept with chance 1 / *factor*, so the thing lasts *factor* times as long (forever with infinite durability; below 1.0 a lost point costs extra). Nothing happens when a mod isn't loaded, and a mod that loads later or swaps its function out again is picked up within a few seconds.
  - *Vehicle armor and plows* get the multiplier only: they're parts of a vehicle, not gear you carry or wear. KI5 armor wears on the driver's computer, in `DAMN.Armor:setPartCondition`, so it's adjusted there before it's sent to the server. Standardized Vehicle Upgrades protection wears in `ATATuning2.Update.Protection` and the Heavy Duty Plow in `PlowBlade.damageBlade`, both on the server.
  - *Knox Packs bags*: that mod rolls a wear chance every ten minutes for each bag you carry, which is divided by the multiplier and your Maintenance bonus, like clothing.
  - *Timber! Chainsaw*: a running saw loses points per kill and on some tree hits. Those points are divided by the multiplier; the Maintenance bonus comes from the watcher, since the saw is in your hands.
  - *Neat Lockpicking*: each use of a store lockpick costs a point, which is kept with the multiplier and Maintenance bonus, on the server in multiplayer. Bobby pins are used up as usual.
  - Sandbox option files can't be conditional, so the vehicle armor checkbox is taken out of the game's table of sandbox pages when none of its mods is active.

### Known quirks

- **Trees:** chopping rolls for wear twice per hit, so the multiplier counts twice there: axes on trees last about 4× as long at the default multiplier, not 2×.
- **Sound:** when a point is refunded, the "tool damaged" sound has already played.
- **Blocked-attack holes in multiplayer, edge cases:** for a moment, another player's computer can run the zombie attacking you: while the server hands it over (at most every 2 seconds), while it's grabbing someone else, or while you ride as a passenger. A tear from a blocked attack then only shows on their screen until your computer next sends your clothing, and is left as in vanilla. A hit that gets through is rolled again on the server, and if the server rules it blocked, its tear is left as in vanilla too.
- **Patched spots:** a blocked attack that tears a patched spot keeps its hole, because Lua can't read a patch's tailoring level to put it back exactly.
- **Vehicle armor with infinite durability:** armor that never wears keeps protecting forever, so the parts behind it never take damage either.
- **Last point:** a point that breaks a tool or garment can't be given back. With infinite durability that only matters for an item already down to its last point: a tool hit by something that skips the wear roll, such as a failed attempt to force a door open, or worn gear that only had 1 condition to begin with, such as a dust mask.

## Install for local testing

Link the mod folder into your local mods folder, then enable **Durable Gear** in the Mods menu:

```bash
ln -s "$PWD/Contents/mods/DurableTools" ~/Zomboid/mods/DurableTools
```

## Development

Unit tests run the mod's Lua against stand-in game objects (Lua 5.1, the same dialect as the game):

```bash
lua5.1 tests/run_tests.lua
```

The engine smoke test boots a throwaway dedicated server with the mod and an in-engine self-test, then shuts it down. It writes only to the work dir you give it:

```bash
PZ_DIR=/path/to/ProjectZomboid/projectzomboid tests/server_smoke.sh /tmp/pz-durable-tools-test
```

Set `EXTRA_MOD_DIRS` to a colon-separated list of other mods' folders (each the one holding `mod.info` or its `42/` and `common/` folders, requirements first) to load them as well and check the hooks against their real code. KI5 armor runs on players' computers only, so a dedicated server can't check it.

The icon, poster and Workshop preview are drawn by `art/make_art.py` (needs Python 3 and `rsvg-convert`). Run it again after changing the drawing:

```bash
python3 art/make_art.py
```
