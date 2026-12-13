# Story 004: Realistic fingers on every weapon

> **Epic**: TECTICA upgrades
> **Status**: Ready
> **Layer**: Presentation
> **Type**: Visual/Feel
> **Estimate**: L
> **Manifest Version**: N/A (minimal — no control manifest)
> **Last Updated**: [set by /dev-story when implementation begins]

## Context

**GDD**: `design/game-brief.md`
**Requirement**: `Brief MVP feature 8`

**ADR Governing Implementation**: N/A (minimal — no ADRs)
**ADR Decision Summary**: N/A (minimal — no ADRs)
**ADR Version**: N/A (minimal — no ADRs)

**Engine**: Godot 4.7 | **Risk**: HIGH
**Engine Notes**: none (no ADR engine-compatibility analysis at minimal)

**Control Manifest Rules (this layer)**: N/A (minimal — no control manifest)

---

## Acceptance Criteria

*From `design/game-brief.md` (owner: "adjunct the finger for realistic look"; Avoid: never move a whole weapon to hide a grip problem), scoped to this story:*

- [ ] In first person, on every gun, the firing hand's middle, ring and little fingers wrap the pistol grip, the thumb wraps the other side, and the index finger rests on the trigger (or along the frame when not firing).
- [ ] The support hand's fingers wrap the handguard or foregrip (vertical and angled grips included) instead of a fist pressed under it.
- [ ] On every knife, all fingers close around the handle with no finger passing through it.
- [ ] No finger passes through the weapon at hip, aim, sprint, reload or inspect; checked with side views for every weapon.
- [ ] The fix moves the hand and fingers, never the whole weapon; wrists stay inside `fp_hand_pose_test` limits; third person still looks right.
- [ ] The existing test suite passes (`fp_hand_pose`, `fps_arm_rig`, `knife`, `animation_response` included).

---

## Implementation Notes

- Read the `tectica-animation-director` skill first.
- The operator glove (`operator_hand.gd`) is one closed fist mesh with two blend shapes and **no finger bones**, so finger-by-finger wrapping needs a glove with finger joints. First find which hand first person uses today: the operator glove, or the rigged FPS arms whose per-gun finger curl is in `fps_hand_contacts.gd`.
- If the rigged arms exist and fit: drive their curl per gun (regenerate `fps_hand_contacts.gd` with `tools/probe_hand_contact.gd` + `tools/fit_hand_contacts.py`, never by hand). If not: build or import a glove with finger bones that keeps the operator look.
- Prove with `tests/previews/grip_diag.gd`, `fps_rig_fit_preview.gd` and `fps_arm_video.gd`; send the owner a short captioned before/after clip (under 30 MiB).

---

## Out of Scope

- Story 003: knife inspect finger motion and karambit blade visibility (builds on this story).
- Gun stats, timing and network messages.

---

## Files

- scripts/characters/operator_hand.gd
- scripts/characters/soldier_rig.gd
- scripts/characters/fps_arm_rig.gd
- scripts/characters/fps_hand_contacts.gd (regenerated)

---

## QA Test Cases

*N/A — no qa-lead specs at this tier; implement against the Acceptance Criteria above*

---

## Test Evidence

**Story Type**: Visual/Feel
**Required evidence**: retained screenshots in `production/qa/evidence/` (each weapon class, eye and side view, before and after) + sign-off in `production/qa/evidence/story-004-realistic-fingers-evidence.md`.

**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: None
- Unlocks: `production/epics/tectica/story-003-knife-karambit.md` (its finger motion uses this story's finger joints)
