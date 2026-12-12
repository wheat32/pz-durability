# Durable Tools

A Project Zomboid (Build 42) mod that makes tools and melee weapons last longer, and longer still as your Maintenance skill grows.

- **Everyone:** tools last twice as long by default.
- **Maintenance:** each level adds another 5% of tool life on top, so Maintenance 10 gives a further 1.5×. This stacks with the game's own Maintenance bonus.
- **Infinite durability:** an optional checkbox that stops tools wearing out at all.
- Works for crafting, building, combat, chopping, digging, foraging and smashing. Head condition and sharpness last longer too.
- Clothing and generators are never changed. Firearms are included by default and can be turned off.

Requires Build 42.22 or later. Works in single-player and multiplayer.

## Sandbox options

You'll find them under **Durable Tools** in the sandbox settings. You pick them when you create a world. In multiplayer, admins can change them later from the Admin Panel, and the mod picks up the new values within a few seconds.

| Option | Default | What it does |
| --- | --- | --- |
| Infinite Durability | off | Tools never lose condition, dull or damage their heads. Overrides the two settings below. Tools that are already damaged stay as they are. |
| Durability Multiplier | 2.0 | How many times longer tools last for everyone, from 0.1 to 10. 1.0 is vanilla; below 1.0 tools wear out faster. |
| Maintenance Bonus Per Level (%) | 5 | Extra tool life per Maintenance level. 0 turns it off. |
| Include Firearms | on | Whether guns get the longer durability too. |

## How it works

Every time you use a tool, the game rolls a 1-in-N chance to take a point of condition. N comes from the item's `ConditionLowerChanceOneIn` × how heavy the use is, plus the relevant skill and your Maintenance level.

- **The multiplier** raises `ConditionLowerChanceOneIn` on each item definition when the world loads. The same stat drives the sharpness and head-condition rolls, so every kind of wear is covered.
- **Infinite durability** sets that stat to one in a million, and the watcher described next gives back any point that still slips through.
- **The Maintenance bonus** can't live on item definitions, because those are shared by all players. Instead, the mod watches the tools you're using: whatever is in your hands, plus the tools a craft or build keeps. Each time one loses a point, it rolls a chance to give the point back. A refund chance *p* makes a tool last 1 / (1 − *p*) times as long. The chance is tuned so the bonus comes out exact, even though the point that breaks a tool can't be refunded.
- **In multiplayer**, wear is applied on the server, so the bonus runs there too. The server sends restored condition to the player, and clients never roll a second time.

### Known quirks

- **Trees:** chopping rolls for wear twice per hit, so the multiplier counts twice there: axes on trees last about 4× as long at the default multiplier, not 2×.
- **Sound:** when a point is refunded, the "tool damaged" sound has already played.
- **Last point:** a point that breaks a tool can't be given back. With infinite durability that only matters for a tool already down to its last point, hit by something that skips the wear roll, such as a failed attempt to force a door open.

## Install for local testing

Link the mod folder into your local mods folder, then enable **Durable Tools** in the Mods menu:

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
