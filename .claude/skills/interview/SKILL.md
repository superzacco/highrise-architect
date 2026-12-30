---
name: interview
description: Ask the user design questions about Highrise Architect without building anything. Use when they want to brainstorm, flesh out the game, or work through open questions.
argument-hint: "[topic, or leave empty for the most important open questions]"
---

Topic: $ARGUMENTS

Read `docs/DESIGN.md` and `docs/QUESTIONS.md`. With no topic, begin with the conflicts, then the
questions that block the current milestone.

Ask in the format CLAUDE.md describes, for as many rounds as the user enjoys. Give
concrete options with their consequences, and use the inspiration games as reference points. Follow
up on interesting answers instead of marching down the list, and suggest ideas the user hasn't
considered. Point out when answers pull against each other.

Finish by moving decisions into DESIGN.md marked [user], removing answered questions, adding new
ones, and summarising what changed in a few lines. Write no game code.
