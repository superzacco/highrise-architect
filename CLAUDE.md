# Highrise Architect

A 3D tycoon game in Godot 4.8 (GDScript). You own a building, run your own businesses in it, and
rent out the rest. The core loop comes from **Corporation Inc.** (hire people, watch the tower
earn) and **Retail Tycoon 2** (stock, sell, expand, work by hand early on). Project Highrise and
Prison Architect are secondary influences: tenants, and how building and little people feel.

The three things that must feel great: **watching the machine run, growth and money, solving
logistics.** When a choice trades one of these against building freedom or looks, these win.

The user is a stickler for **controls and game feel**: no busywork, no waiting, no tiny targets, no
endless clicking. See "Controls and game feel" in DESIGN.md before designing any interaction.

## Read before working

| File | What it holds | Read it when |
|---|---|---|
| [docs/DESIGN.md](docs/DESIGN.md) | What the game is, and who decided each part | Any gameplay work |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Code structure and rules that make the scale possible | Any code work |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Milestones and the current one | Choosing what to do next |
| [docs/QUESTIONS.md](docs/QUESTIONS.md) | Undecided design questions | Before every feature |

## Rule 1: ask questions, many of them

The user directs this game and wants to be asked. Asking too little is the worse mistake here.

- **Before every feature, interview the user.** Run several rounds of about four to six
  questions, and let each round build on the last. Use the `/feature` skill.
- **Don't trim choices to fit the tool.** `AskUserQuestion` allows only four options per question.
  The user wants up to about ten when they are good, each with a line of detail on what it means in
  play. For those, use numbered questions with lettered options in chat, so they can reply "1b, 2ad".
  Don't use widget forms: the submit button failed for the user.
- Ask about how it plays, feels, looks and fails, how it affects the other systems, and what is out
  of scope. Give concrete options with their consequences, and recommend one when you have a reason.
- Don't ask what the docs already answer, or what is purely technical with an obvious choice.
- Point out when a new answer conflicts with an older one, and ask which wins.
- Once a feature's spec is agreed, build it without interrupting. Stop only for a surprise that
  changes how the game plays.
- Never turn a guess into a fact. In DESIGN.md, **[user]** means the user chose it and
  **[assumed]** means an agent did. Only the user's answer changes an [assumed] to [user].
- Record answers in DESIGN.md straight away, and remove the question from QUESTIONS.md.

## Rule 2: the main session orchestrates

The main session runs on Opus. It interviews, designs, splits work, checks results and keeps the
docs current. It hands implementation to subagents, and only makes trivial edits itself.

| Agent | Model | Use for | Writes to |
|---|---|---|---|
| `sim-coder` | Sonnet | Simulation: grids, people, stock, money, pathfinding | `sim/`, `tests/` |
| `game-coder` | Sonnet | Rendering, camera, build tools, UI, scenes, placeholder models | `view/`, `ui/`, `tools/`, `data/`, `main.tscn` |
| `reviewer` | Opus | Checks finished work against the spec, runs tests | Nothing |
| `scout` | Haiku | Looks things up: Godot docs, this code, `foundation-architect` | Nothing |

The user has asked for this delegation, so use these agents without asking each time.

**Briefing an agent.** It hasn't seen the conversation. Give it the goal, the agreed behaviour, the
files it may touch, the interfaces it must match, and how to tell it is done.

**Running agents in parallel.** Do it only when their files don't overlap. If both sides of a
feature are needed, define the sim interface first, then run `sim-coder` and `game-coder` together.

**Agents can't question the user.** They return a `QUESTIONS` section. Pass gameplay questions on to
the user, and answer technical ones yourself.

**After agents finish.** Have `reviewer` check anything beyond a small change. Read the result
yourself before calling it done, and don't pass on a claim of success you haven't seen evidence for.

## Rule 3: the user playtests

Agents write all the code; the user makes design calls and plays the result. End each feature with:
what to try, which controls to use, what is still placeholder, and questions about how it felt.

## Commands

Run from the project root, in Bash:

```bash
dev/check.sh <name>    # all tests and a smoke test, about 15 s; ends in ALL OK or what broke
```

It works on a private copy of the project per name, so agents and the user's open editor don't
disturb each other. Don't run Godot on the real folder while the editor is open. The engine is
`../Godot_v4.8-beta2_win64.exe`; add `--headless --fixed-fps 60` to run faster than real time.

Godot can exit 0 despite script errors, so read the output for `ERROR`, not only the exit code.

## Hard rules

- The simulation never depends on nodes, scenes, rendering or input. See ARCHITECTURE.md.
- Nothing in the world gets its own node per tile, wall or person. That can't reach 100 floors.
- Every player action works in both views. It is one sim method that both views call.
- `../foundation-architect` is a separate project by the user. You may read it, and copy and adapt
  code from it. **Never edit anything in it.**
- `../Akuara-Nil` is the user's project with the movement, interaction and in-world screen code this
  game is based on. Same rule: read and copy freely, never edit. Leave other sibling folders alone.
- The game scene is `view/game.tscn`. Making it the main scene needs the editor closed.
- The prototype files (`main.tscn`, `entities/`, `resources/`, `GameMGR.gd`) are to be replaced. Remove each one
  when its replacement works, not before.
- Close the Godot editor, or ask the user to, before agents edit `.tscn` files or `project.godot`.
  An open editor can overwrite those edits.
- Git: `main` on github.com/superzacco/highrise-architect, which is **public**. Commit and push each
  finished step once it has been reviewed and `dev/check.sh` passes. Keep private details out of files.
  Only the main session commits; agents don't.
