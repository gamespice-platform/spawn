[![Spawn - GameSpice addon](https://raw.githubusercontent.com/gamespice-platform/spawn/main/docs/banner.png)](https://moddingcommunity.com/a/54-gs-spawn)

Decides where players, NPCs and props enter the world, and why that place rather than another. It answers the question and emits a signal; your game does the moving.

Requires Godot 4.7+.

GameSpice addon, MIT licence, built with Claude Code. Its headless tests are `examples/spawn_selftest.tscn` and `examples/entity_spawner_selftest.tscn`. The games in [Zee's Games](https://zeesgames.com) are built on GameSpice and run on live servers, so spawn choices here are made in real matches. Bug reports go to the [issue tracker](https://github.com/gamespice-platform/spawn/issues).

## What it looks like

![Spawn protection bubbles on two of three bodies](https://raw.githubusercontent.com/gamespice-platform/spawn/main/docs/spawn.jpg)

Spawn protection bubbles on two of three bodies, in a demo scene with placeholder data.

## What it does

| Feature | State |
| --- | --- |
| Spawn areas in 3D and 2D that hold many spawns (`GSSpawnArea3D`, `GSSpawnArea2D`) | Works |
| Selectors: `random`, `safest`, `furthest`, `round_robin`, `nearest_friend`, `first` | Works |
| Conditions: `MinimumEnemyDistance`, `OutOfSight`, `NotOccupied`, `MetaEquals`, or your own | Works |
| Fall back to a spawn when nothing passes, with `fell_back` set and a reason | Works |
| Respawn timers: `queue_respawn`, `take_due`, `wave_respawn` | Works |
| Safe zones (`protects_key`) | Works, your damage code enforces it |
| Entity spawner for NPCs and props | Works |

## Install / Getting started

1. Get [Godot 4.7+](https://godotengine.org/download).
2. Either use [GameSpice Bootstrap](https://github.com/gamespice-platform/bootstrap), which clones every project and links the addons, or copy `addons/gs_spawn/` and [GameSpice Core](https://github.com/gamespice-platform/core)'s `addons/gs_core/` into your project and enable both in *Project > Project Settings > Plugins*.

```bash
git clone https://github.com/gamespice-platform/spawn
cp -r spawn/addons/gs_spawn your-project/addons/   # then enable the plugin; copy gs_core too
```

## Use

```gdscript
var spawns := GSSpawnDirector.new()
spawns.rules = GSSpawnRules.team_deathmatch()
spawns.tick_rate = 64
spawns.enemies_fn = func(team): return positions_of_enemies_of(team)
spawns.can_see_fn = func(a, b): return physics.query().line_of_sight_3d(world, a, b)
add_child(spawns)
spawns.refresh()                       # collect the markers in the level

var res := spawns.choose(GSSpawnRequest.make("ada", &"blue", &"rifleman", tick))
if res.ok:
    var choice: GSSpawnChoice = res.value
    player.global_transform = choice.transform
    if choice.fell_back:
        push_warning("this map's spawn conditions can never all be satisfied")

# Once a tick: expires protection and drains respawn timers.
for key in spawns.advance(tick):
    respawn(key)
```

`can_see_fn` is supplied by you because this addon has no opinion about which collision layers count. It does not know what health is either.

## Areas

`GSSpawnArea3D` and `GSSpawnArea2D` hold as many spawns as they have room for, and pick the point inside per request. A single point cannot start a round: sixteen capsules at one coordinate get launched across the map.

An area can also be a safe zone. Your damage code asks, and this addon never enforces it:

```gdscript
if area.protects_key(victim_key, attacker_team):
    return 0.0
```

## Ways to choose

| Selector | Picks |
| --- | --- |
| `random` | Uniform. Best for deathmatch: a safest-first rule sends everyone to the same quiet corner. |
| `safest` | Highest score: far from enemies, out of sight, not recently used, not occupied. |
| `furthest` | Furthest from the nearest enemy, nothing else. |
| `round_robin` | Each in turn. Predictable, for a tutorial or a test. |
| `nearest_friend` | Beside a living team-mate. |
| `first` | The first that passes, for a course with one start. |

## Conditions

`GSSpawnCondition.allows()` is a veto and `bonus()` is a preference. Keep them apart: a veto written as a big penalty still picks the forbidden site when it is the only one left.

| Shipped condition | Vetoes |
| --- | --- |
| `MinimumEnemyDistance` | Sites too close to an enemy. |
| `OutOfSight` | Sites an enemy can see. |
| `NotOccupied` | Sites with someone on them. |
| `MetaEquals` | Sites whose metadata does not match. |

Subclass `GSSpawnCondition` for your own.

When nothing passes, something still spawns (`fall_back_when_nothing_passes`, default on), because a black screen looks like a crash. The choice comes back with `fell_back` set, a reason, a log warning and a signal, since a map whose conditions can never be met is a content bug.

## Respawn timers

`queue_respawn`, `take_due` and `advance`. Queuing somebody twice keeps the earlier time. Due keys come out sorted so two machines agree. `wave_respawn` holds everybody until the next wave boundary.

Randomness is seeded per request from `(seed, tick, key)`, so a server and a client that saw different numbers of other spawns still agree on the point.

## Settings

`GSSpawnRules` is a `GSConfig`: exported defaults, then a JSON file, then environment, then command line.

## Match

GameSpice Match has its own simpler `GSSpawnPoint` and `GSSpawnSelector` (one point per player, dependency-free), which stay. Use GameSpice Spawn when you need areas, conditions, waves, protection or 2D.

## Testing

Import the project once, then run the self-test scene in `examples/` headless with Godot.

## Documentation

- [`docs/design.md`](docs/design.md): GameSpice Spawn design.
- [`docs/entity-spawner.md`](docs/entity-spawner.md): GSEntitySpawner: spawn anything from a profile.
- [`docs/ingame-editor.md`](docs/ingame-editor.md): In-game map editor.
- [`docs/map-data-tools.md`](docs/map-data-tools.md): Map data tools: spawns, stragglers, soak tests and sharing.
- [`docs/world-edit.md`](docs/world-edit.md): world-edit.md.

## Used by

### Zee's Games

Zee's Games is a collection of games I made on GameSpice, for demonstration and for fun. They show what the platform can do, and they run on live servers you can join. Anybody can create games on GameSpice, and each addon is its own repository and can be used separately from the games and from the rest of GameSpice.

These games vendor this addon:

- [Fatal Contact](https://zeesgames.com/fatal-contact)
- [Airdrift](https://zeesgames.com/airdrift)
- [Playlot](https://zeesgames.com/playlot)
- [Hungario](https://zeesgames.com/hungario)
- [Buses From Hell](https://zeesgames.com/buses-from-hell)
- [Smash Copter](https://zeesgames.com/smash-copter)
- [Zombie Zone](https://zeesgames.com/zombie-zone)
- [Hide n Seek](https://zeesgames.com/hide-n-seek)
- [Prop Hunt](https://zeesgames.com/prop-hunt)
- [Murder Mystery](https://zeesgames.com/murder-mystery)
- [Deathrun](https://zeesgames.com/deathrun)
- [Wipeout](https://zeesgames.com/wipeout)
- [Dangerous Delivery](https://zeesgames.com/dangerous-delivery)
- [Look At Me](https://zeesgames.com/look-at-me)

The whole collection is at [zeesgames.com](https://zeesgames.com).

## Status

GameSpice is still a big work in progress and in active development. A lot of it works, but it is not ready yet.

GameSpice and the games built on it are now over 1.5 million lines of code as a whole. There is a lot to it, and that is a big part of why things take time. It is developed by one person right now, [gamemann](https://github.com/gamemann).

Expect rough edges and breaking changes. No dates are promised. Report problems on the [issue tracker](https://github.com/gamespice-platform/spawn/issues).

## Licence

MIT licence, see [LICENSE](LICENSE). The only closed part of the [**GameSpice**](https://gamespice.net) platform is the web back end; you can use your own instead of GameSpice's.
