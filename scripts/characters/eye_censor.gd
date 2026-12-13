extends RefCounted
## A flat black censor bar across every character's eyes (owner's style choice). It sits on the rig's head, so it
## follows every animation; in first person the head only casts shadows (soldier_rig.gd set_first_person), so the
## bar never blocks the player's own view. Placed for whichever face shows: the procedural head or the tactical
## soldier model (its eyes measured in model_skin.gd TACTICAL_EYE).

const ML = preload("res://scripts/core/mesh_lib.gd")
const ModelSkin = preload("res://scripts/characters/model_skin.gd")
const NAME := "EyeCensor"

## Centre and size (width, height, depth) in head space. The procedural bar sits just in front of goggles and
## glasses (their front is at z -0.117), wide enough to hide the goggle frame.
const HEAD_AT := Vector3(0.0, -0.006, -0.128)
const HEAD_SIZE := Vector3(0.17, 0.036, 0.008)
const MODEL_AT := Vector3(0.0, ModelSkin.TACTICAL_EYE.y + 0.002, ModelSkin.TACTICAL_EYE.z - 0.06)
const MODEL_SIZE := Vector3(0.2, 0.046, 0.008)

static var _mat: StandardMaterial3D


## (Re)places the bar on `rig.head`. Call after the body is built and after a character model is applied.
static func fit(rig: Node3D) -> void:
	var head: Node3D = rig.get("head")
	if head == null:
		return
	var old := head.get_node_or_null(NAME)
	if old != null:
		head.remove_child(old)
		old.queue_free()
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.albedo_color = Color.BLACK
	var skin = rig.get("model_skin")
	var tactical: bool = skin != null and bool(skin.get("tactical_soldier"))
	var bar := MeshInstance3D.new()
	bar.name = NAME
	bar.mesh = ML.box(MODEL_SIZE if tactical else HEAD_SIZE)
	bar.material_override = _mat
	bar.position = MODEL_AT if tactical else HEAD_AT
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if bool(rig.get("fp_mode")) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	head.add_child(bar)
