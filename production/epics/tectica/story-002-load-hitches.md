# Story 002: Remove load hitches

> **Epic**: TECTICA upgrades
> **Status**: Ready
> **Layer**: Core
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: [set by /dev-story when implementation begins]

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 6`

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (First minute: deploy and be moving within seconds), scoped to this story:*

- [ ] Loading Forest no longer freezes for ~1 s in `_build_forest`: the loading screen keeps animating, and the longest single frame of `perf_suite.gd load_forest` is clearly lower than before (numbers logged before and after).
- [ ] The first frame after the loading screen on each map has no shader-compile stall: `load_forest` and `load_town` show no frame over 100 ms once the map is shown.
- [ ] The finished map is the same as before (same trees, grass, props and collisions).
- [ ] The existing test suite passes as before.

---

## Implementation Notes

- `scripts/world/forest_level.gd` already builds in steps (`_build_start, _plan_and_ground, … _build_forest`); split `_build_forest` into smaller steps the same way.
- Shader warm-up: follow how v1.51 warms gun and infected effects under the loading screen (commit `c379afd`), and extend it to each map's materials.
- Check `docs/engine-reference/godot/` before using any 4.7 API (e.g. the shader baker).

---

## Out of Scope

- Story 001: zombie pooling.
- Main-menu start-up time.

---

## Files

- scripts/world/forest_level.gd
- scripts/world/level.gd

---

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

*At `qa.level: minimal` tests are waived (advisory).*

**Story Type**: Integration
**Required evidence**: `perf_suite.gd` before/after JSON lines for `load_forest` and `load_town` (advisory).

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: None
- Unlocks: None
