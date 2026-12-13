# Game Brief: TECTICA

<!-- Written 2026-12-09 by /adopt for an existing game (v1.54.0-beta). Everything below the
"In your words" section was worked out from README.md, project.godot and the handoff notes
(Project_tectica/TODO-NOTES.md), so it is marked *(inferred (strong))* unless the owner said it. -->

## In your words
"Use the new skill to upgrade the game"
"Also adjunct the finger for realistic look"

**Pitch:** A tactical military shooter you can play top-down or in first person, from stealthy campaign missions to zombie waves and online deathmatch. *(inferred (strong))*

**Genre:** Tactical shooter (campaign, wave survival, PvP / bot deathmatch) *(inferred (strong))*

**Controls:** Keyboard and mouse: move, aim down sights, fire, sprint, slow walk (silent), crouch, jump / vault, takedowns; switchable top-down, third-person and first-person views. Press-to-toggle options for aim, sprint and slow walk. *(inferred (strong))*

**Question:** Which upgrades make the next release feel better to play, without breaking what already works? *(inferred (strong))*

**Hooks:** One game, three cameras (top-down, third, first person); a gunsmith with attachments and skins on real-model guns; stealth that the mission grade rewards. *(inferred (strong))*

**Intent:** needs N players: online co-op and PvP, from README *(inferred (strong))*

## Look and references
- Look: grounded military; earth-tone UI (sand text, olive buttons, dark-brown panels, red only for danger and enemies), Saira font; code-generated soldiers and forest map, asset-pack guns and maps. *(inferred (strong))*
- References: NOT GIVEN — owner to fill.
- View: 3D · Camera: switchable top-down, third person and first person. *(inferred (strong))*

## First minute
The player picks a mode and map from the menu, deploys, and is moving and shooting within seconds; Training mode is a guided course that teaches every move. *(inferred (strong))*

## Challenge
Campaign guards raise an alarm and flank in squads; zombie waves grow and spawn out of view; deathmatch bots and players fight with fair spawns. Dying ends the life or the run; the mission grade drops when the alarm goes off. *(inferred (strong))*

## Core loop
- Deploy → fight or sneak through the objective → earn a grade, kills or the next wave → change loadout in the gunsmith → deploy again. *(inferred (strong))*

## Goal & fail state
- Campaign: complete the chapter's objectives and exfil; fail on death. Survival: last as many waves as possible. Deathmatch: top the scoreboard. *(inferred (strong))*

## Features
- [x] Campaign Chapters 1 and 2 with stealth, takedowns, radio lines and a graded debrief
- [x] Zombie Survival waves, online co-op and PvP / bot deathmatch, Training mode
- [x] Gunsmith: model guns, attachments, weapon and attachment skins
- [x] First-person animation set: grips, in-view reloads, sprint carry, per-gun recoil
- [ ] Zombie object pooling, so big waves stop allocating new zombies *(inferred (strong))*
- [ ] Remove the remaining load hitches: Forest's ~1 s `_build_forest` step and the first-draw shader compile on each map *(inferred (strong))*
- [ ] Knife inspect and karambit: visible finger motion and a blade that isn't hidden behind the fist *(inferred (strong))*
- [ ] Realistic fingers: each finger wraps the grip, handguard or handle on every gun and knife instead of a closed fist, with a trigger finger on the trigger

## Your systems
- campaign · in the slice
- zombie survival · in the slice
- online co-op and deathmatch · in the slice
- gunsmith · in the slice

## Keep
-

## Avoid
- Never rotate or move a whole weapon to hide a grip problem *(from the animation-director skill rules)*
- Don't revert work made by Codex in the working tree *(from the handoff notes)*

## Out of scope
- No engine change away from Godot 4.7 *(guessed)*

## Build order
1. Zombie object pooling: the risk is frame drops in late waves, and Survival is where it shows; prove with `tests/perf/zombie_stress.gd` before and after.
2. Load hitches on Forest and first-draw shader compiles.
3. Realistic fingers on every weapon (the knife inspect's finger motion builds on it).
4. Knife inspect and karambit visibility.

---
**Kill condition:** Drop an upgrade if it lowers the test suite's pass count or the zombie stress frame time after two attempts. *(guessed)*

**Who it's for / what they feel:** Players who want tactical, readable gunfights and stealth, solo or with friends. *(inferred (strong))*

**Games you love / don't:** NOT GIVEN — owner to fill.
