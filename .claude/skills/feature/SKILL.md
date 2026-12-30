---
name: feature
description: Take a Highrise Architect feature from idea to playable - interview the user, agree a spec, delegate to subagents, review, and hand over for playtesting. Use whenever the user wants to add or substantially change a gameplay feature.
argument-hint: "[feature name or idea]"
---

Feature: $ARGUMENTS

If no feature is given, suggest the next unfinished one in `docs/ROADMAP.md` and ask.

## 1. Prepare

Read the four docs and the related code. List what is already decided, what is only [assumed], and
what is open in `docs/QUESTIONS.md`. Send `scout` for facts you lack.

## 2. Interview

Ask several rounds, in the format CLAUDE.md describes. Start with what shapes everything
else, and let each answer guide the next round. Cover:

- what the player does and sees, step by step
- what makes it satisfying, and what makes it go wrong
- how it affects money, people, stock and space
- how it changes from 5 people to 5,000
- what is deliberately left out for now

Keep going until you could describe a minute of play without inventing anything. Raise conflicts
with earlier answers. If the user says "you decide", choose, and mark it [assumed].

## 3. Agree the spec

Write `docs/specs/<feature>.md`: a short description of how it plays, exact rules and starting
numbers, what is out of scope, the sim interface, and a checklist for "done". Mark each assumption.
Update DESIGN.md and QUESTIONS.md, summarise the spec in chat, and get the user's go-ahead before
any code is written.

## 4. Build

Split the spec into tasks with files that don't overlap. Settle the sim interface first, then brief
`sim-coder` and `game-coder` as described in `CLAUDE.md`, in parallel where possible. Collect
their questions; ask the user only the ones that change how the game plays.

## 5. Check

Send the work and the spec to `reviewer`. Have the coder fix real problems, then check again. Run
the smoke test and tests yourself.

## 6. Hand over

Tell the user what to try and how, what is placeholder, what was assumed and what is unverified.
Tick off ROADMAP.md. Then ask how it felt to play, and what to change before moving on.
