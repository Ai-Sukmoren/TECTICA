# Adoption Plan

> **Generated**: 2026-12-09
> **Project phase**: Production (293 GDScript files, v1.54.0-beta)
> **Engine**: Godot 4.7 (installed: 4.7.2-stable)
> **Template version**: v1.0+ (Claude Code Game Studios framework 1.3.0)
> **Workflow tier**: minimal (from the default rigor; no `modes:` pinned)

Work through these steps in order. Check off each item as you complete it.
Re-run `/adopt` anytime to check remaining gaps.

---

## Step 1: Fix Blocking Gaps

None found. This is not a v1.0 project (no legacy `production/stage.txt`,
`review-mode.txt` or filled `technical-preferences.md`), and there are no GDDs,
ADRs or systems index whose format could break a skill.

---

## Step 2: Fix High-Priority Gaps

### 2a. Engine not configured
The template did not know the game is Godot, so engine-aware skills and the
specialist routing had nothing to read.
**Fix**: wrote `project.yaml` (engine, specialists, naming, performance, commands,
`project.stage: Production`) from `project.godot` and `export_presets.cfg`.
**Time**: 5 min
- [x] `project.yaml` written; `yaml-helper.sh` reads `engine.name = Godot`, `engine.version = 4.7`

### 2b. No engine reference docs
Agents had no Godot 4.5–4.7 reference to check API calls against.
**Fix**: added the template's Godot 4.7 reference to `docs/engine-reference/godot/`
and recorded `Installed at pin time: Godot 4.7.2-stable`.
**Time**: 5 min
- [x] `docs/engine-reference/godot/VERSION.md` present, version matches the project

### 2c. No game brief
At the minimal tier the brief is the whole design doc, and `/create-stories`
writes one story per unchecked Features item. Without it there is nothing to plan from.
**Fix**: wrote `design/game-brief.md` from README.md and the handoff notes. Built
features are checked; the three unchecked items are upgrade candidates taken from
the open items in `TODO-NOTES.md`, marked *(inferred (strong))*.
**Time**: 30 min
- [x] `design/game-brief.md` written
- [x] Owner confirmed all three upgrade items under **Features** and the **Build order** (2026-12-09)
- [ ] Owner fills **References** and **Games you love / don't** (optional)

---

## Step 3: Bootstrap Infrastructure

Not on the minimal path — the brief's build order is the plan. Next: `/create-stories`
(or `/dev-story` once stories exist).

---

## Step 4: Medium-Priority Gaps

### 4a. Naming conventions
- [x] Set in `project.yaml` (`naming.*`, Godot defaults that match the codebase)

### 4b. Performance budgets
- [x] Set in `project.yaml`: 60 fps target (`run/max_fps=60`), 16.67 ms frame budget, `enforce: warn`.
  Draw-call and memory ceilings left `null` — measure with `tests/perf/perf_suite.gd` before setting them.

---

## Step 5: Optional Improvements

### 5a. Forbidden patterns and allowed libraries
Empty by design. Candidates from the animation-director rules: never rotate or move a
whole weapon to hide a grip problem; keep wrists inside `fp_hand_pose_test` limits.
- [ ] Add to `.claude/docs/technical-preferences.md` if wanted

---

## What to Expect from Existing Stories

There are no existing stories. The first ones will come from `/create-stories`.

---

## Notes for this repo

- `.claude/` is gitignored. `project.yaml`, `design/` and `docs/engine-reference/` and this
  plan are new **untracked** files — nothing was committed.
- Review mode resolves to `solo` (from `modes.rigor: minimal`). To change depth, set
  `modes.rigor`, or pin it locally with `/project-settings --local modes.review_mode=<full|lean|solo>`.
- The template's own `CLAUDE.md`, rules, hooks and settings were not installed.

---

## Re-run

Run `/adopt` again after completing Step 2 to verify all blocking and high gaps
are resolved. The new run will reflect the current state of the project.
