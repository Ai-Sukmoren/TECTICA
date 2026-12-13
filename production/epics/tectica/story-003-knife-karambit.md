# Story 003: Knife inspect fingers and karambit blade

> **Epic**: TECTICA upgrades
> **Status**: Ready
> **Layer**: Presentation
> **Type**: Visual/Feel
> **Estimate**: M
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: [set by /dev-story when implementation begins]

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 7`

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (Hooks: the gunsmith and real-model weapons; Avoid: never move a whole weapon to hide a grip problem), scoped to this story:*

- [ ] During a knife inspect in first person, the fingers visibly move (roll or re-grip), not one rigid fist.
- [ ] Holding the karambit in first person, most of the blade is visible at idle, on the swing and during the inspect, not hidden behind the fist.
- [ ] The fix moves the hand and fingers, not the whole knife; wrists stay inside `fp_hand_pose_test` limits.
- [ ] Other knives and every gun hold exactly as before; the suite passes (`fp_hand_pose`, `fps_arm_rig`, `knife` tests included).

---

## Implementation Notes

- Read the `tectica-animation-director` skill before starting.
- First check the current state: `fps_hand_contacts.gd` now has per-finger curl data for the karambit, so the finger-joint limit in the handoff notes may be partly solved.
- Holds live in `soldier_rig.gd` (karambit reverse grip, ~line 87) and `fps_arm_rig.gd`.

---

## Out of Scope

- New knives or new animations beyond the inspect.

---

## Files

- scripts/characters/soldier_rig.gd
- scripts/characters/fps_arm_rig.gd
- scripts/characters/fps_hand_contacts.gd

---

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

**Story Type**: Visual/Feel
**Required evidence**: retained screenshots in `production/qa/evidence/` (karambit idle, swing, inspect; before and after) + sign-off in `production/qa/evidence/story-003-knife-karambit-evidence.md`. Also a short captioned before/after clip for the owner.

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/tectica/story-004-realistic-fingers.md` (finger joints for the inspect motion)
- Unlocks: None
