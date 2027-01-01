# Architecture

The target is 100 floors and 5,000+ people, and simulation beats looks. The user chose the engine,
the language plan and the near/far split for people. The rest is the starting technical plan:
change it when measurements say so, and update this file when you do.

## Shape

```
sim/     Plain data and logic. No nodes, scenes, input or rendering. Runs headless.
view/    Reads the sim and draws it: grid meshes, people, cameras.
tools/   Turns mouse and keyboard into calls on the sim: build tool, active grid, selection.
ui/      HUD, menus, reports.
data/    Resource files that define tiles, objects, goods, jobs and research.
tests/   Headless tests and benchmarks for sim/.
assets/  Textures, models, sounds.
```

Dependencies point one way: `view/`, `tools/` and `ui/` may use `sim/` and `data/`. `sim/` may use
only `data/`. The view learns of changes through sim signals or by reading state, and it never
changes sim state itself. `tools/` and `ui/` change it only through public sim methods that check
the action is valid (for example `can_place_wall()` and `place_wall()`).

## Simulation

- **Fixed tick**, separate from frame rate. Game speed runs more ticks per frame, not longer ones.
- **Repeatable.** All randomness comes from one seeded generator owned by the sim. The same seed
  and the same actions give the same result, which is what makes it testable.
- **People are arrays, not objects.** Keep position, state, goal and so on in packed arrays indexed
  by person id. Names, traits and other rarely used details can live in ordinary objects.
- **Sleep until needed.** Someone sitting at a desk for an hour, or on a timed trip, costs nothing
  until their next scheduled event. Don't loop over everyone every tick.
- **Near and far people.** On viewed floors a person follows a real path. Elsewhere, the trip is a
  duration worked out from the same route, including elevator waits. Both must cost and earn the
  same; keep a test that runs one scenario both ways and compares the totals.
- **Goods are always counted.** Far away, a box may skip the visible walk, but it is always in one
  known place: dock, storage, someone's hands, shelf or sold.

## Grids

- Cells are half a meter (`BuildGrid.CELL`) and levels 2.75 m high. People are 1 m wide when paths are
  planned, and paths run over cell corners.
- A `BuildGrid` has an id, an origin, a rotation around the vertical axis, a floor height, and
  floors of cells. A plot or building can hold many. Code that assumes a single global grid is a bug.
- A location is always **grid id + floor + cell**. Convert to world space only in the view, the
  tools, and where a connector joins two grids.
- Each wall belongs to a cell **edge**. A cell stores only its north and west edges, so every edge
  has exactly one owner. Go through one helper rather than repeating the edge arithmetic.
- The **active grid** is a tool concept, not a sim one. The tools pick or snap to a grid, and then
  call the sim with that grid's id.
- **Connectors** (doorway, corridor, skybridge) link an edge in one grid to an edge in another. To
  pathfinding they are links like doors, stairs and elevators.
- Floors are stored in chunks, so one edit rebuilds a small area and empty space costs little.

## Pathfinding

Use two levels: first room to room through doors, stairs, elevators and connectors, then cell to
cell inside a room. Cache the room-level routes and invalidate only what an edit touched. A single
path search over every cell in the tower is not acceptable.

## Rendering

- Draw floors, walls, objects and people with `MultiMesh` or merged chunk meshes.
- Hide floors above the viewed one. Update visuals only for what is visible.
- Build people from a few shared simple shapes, with per-instance data choosing their look.

## Performance

- Start in GDScript with full static typing, written so a hot part can be swapped out whole.
- Move a system to native code (Rust or C++) only after a benchmark shows it is the problem, and
  only after asking the user.
- Keep a headless benchmark for the sim. Record its results in this file with the date and the
  scenario, and compare after any change to people or pathfinding.

**Pathfinding, 2026-12-30** (`tests/bench_paths.gd`, a 48 x 48 m floor of half-meter cells, 48 rooms and
shelf rows, 60 destinations, 5,000 people, 200 new paths per tick, on the user's laptop; the old
1 m cells for comparison, run back to back):

| Per tick | 1 m cells | 0.5 m cells |
|---|---|---|
| Steady use | 1.5 ms | 2.1 ms, 2.7 with a staff door on the floor |
| First tick after placing one crate | 10 ms | 41 ms, 136 with a staff door |
| First tick after a wall across the whole floor | 74 ms | 301 ms |

Timings on this laptop swing by up to 1.5x. Steady use is fine. The ticks after an edit are too slow
for a big, busy floor, because every cached field is repaired at once. First remedy: spread the
asking, as below. If that isn't enough, a native search, which needs the user's approval.

A level with a staff door is kept twice, for staff and for everyone else, which doubles its cached
fields (limit 256 over all levels).

Each set of goals has one cached distance field that everyone going there shares, so keep the number
of different goal arrays small. When
`version` changes, let only a fixed number of people ask again per tick, in id order: that spreads
the hitch after an edit, and a count (not a time limit) keeps the same seed repeatable.

**Customers, 2026-12-31** (`tests/bench_people.gd`, 5,000 people, 60 displays, 24 tills, the same laptop;
the whole world tick, path repair left out). Steady ticks average 5.2 ms.

| Worst tick after | Time | Goal 40 ms |
|---|---|---|
| nothing, steady | 10 ms | met |
| one crate | 29 ms | met |
| a wall across the whole floor | 49 ms | missed, 1 tick of 150 |
| furniture on a shopper | 39 ms | met |
| 200 trapped people stepping out | 6 ms | met |

Path repair adds up to 17 ms to a tick. Repeat runs moved the worst ticks by up to 15 ms. The remedy for
the wall is to spread the walkers' check of their routes over several ticks.

## Saving

Save sim state only, with a version number from the first save format. The view is rebuilt from it.
Refer to things by id rather than by node path.

## GDScript style

- Godot's official style: tabs, `snake_case` files, functions and variables, `PascalCase` classes.
- Static types on every variable, parameter and return value.
- Tunable numbers belong in `data/` resources, not in code, so the user can balance the game in the
  editor.
- Avoid new autoloads. Pass dependencies in.

## Worth borrowing from `../foundation-architect`

It already has a job board, multi-floor pathfinding, MultiMesh grid rendering with wall cutaway, a
camera rig and a freight elevator. Adapt them with care: it uses one grid, full-tile walls and one
cell-level search over all floors, and all three of those are wrong for this project.
