# Story 001: Zombie object pooling

> **Epic**: TECTICA upgrades
> **Status**: Ready
> **Layer**: Core
> **Type**: Integration
> **Estimate**: L
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: [set by /dev-story when implementation begins]

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 5`

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (Goal & fail state: Survival lasts as many waves as possible), scoped to this story:*

- [ ] Zombies that die in Survival are returned to a pool and reused for later spawns instead of `Zombie.new()` + `queue_free()`; corpses still stay on the ground and are cleared as today.
- [ ] A reused zombie starts every wave exactly like a new one: full health, its type and skin, all limbs and hit zones back, no leftover AI target, ragdoll, blood or sound state.
- [ ] Late waves run no slower than before: `tests/perf/zombie_stress.gd` frame time (average and worst) is equal or better than the pre-change run, logged before and after.
- [ ] Online co-op still works: clients see the same zombies, spawns and deaths as the host.
- [ ] The existing test suite passes as before (`python -I tools/run_tests.py`).

---

## Implementation Notes

- Spawns are in `scripts/modes/wave_director.gd` (`Zombie.new()` at the puppet and wave spawn paths); corpse clean-up `queue_free`s there too.
- Reset every per-life field in `scripts/characters/zombie.gd`, including the limb-loss state, `_hit_zone`, `_repath` and skin (`zombie_skin.gd`).
- Check `docs/engine-reference/godot/` before using any Godot API you are not sure of (4.7 is past the model's training).

---

## Out of Scope

- Story 002: load hitches.
- Changing zombie stats, wave sizes or spawn rules.

---

## Files

- scripts/modes/wave_director.gd
- scripts/characters/zombie.gd
- scripts/characters/zombie_skin.gd (only if the skin needs a reset hook)

---

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

*At `qa.level: minimal` tests are waived (advisory).*

**Story Type**: Integration
**Required evidence**: zombie stress before/after numbers in the story's completion note (advisory); test suite log.

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: None
- Unlocks: None
