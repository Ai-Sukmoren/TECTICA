extends RefCounted
## Shaders + meshes for the forest: ground (grass / dirt road mask), foliage
## with wind sway and top-down see-through fade, wind-blown grass, creek
## water, and the day/night sky.

const M = preload("res://scripts/core/materials.gd")

## Every material that fades around the player in top-down view.
static var fade_materials: Array = []


static func _noise(freq: float, seed_value: int, size: int = 256) -> NoiseTexture2D:
	return M.noise_texture([Color.BLACK, Color.WHITE], [0.0, 1.0], freq, seed_value, false, false, size)


# ------------------------------------------------------------------ ground

const GROUND_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
// mask: r = dirt road, g = trodden, b = creek mud, a = forest floor (under canopy)
uniform sampler2D mask : filter_linear, repeat_disable;
uniform sampler2D noise_a : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_b : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// scanned ground (ambientCG): colour normalised by its mean so the palette above stays in charge
uniform sampler2D scan_grass : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scan_forest : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scan_grass_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scan_forest_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scan_grass_r : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float scan_on = 0.0;
uniform float map_size = 200.0;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = wpos.xz;
	vec4 m = texture(mask, p / map_size + 0.5);
	float macro = texture(noise_a, p * 0.0045 + 0.11).r;    // big meadow patches
	float n1 = texture(noise_a, p * 0.014).r;
	float n2 = texture(noise_b, p * 0.21).r;
	float n3 = texture(noise_a, p * 0.09 + 0.37).r;
	float fine = texture(noise_b, p * 1.1 + 0.5).r;           // grass clumps
	float grain = texture(noise_a, p * 3.3).r;                // pebbles / needles

	// meadow: lush and dry patches, damp moss, sparse clumps
	vec3 grass = mix(vec3(0.05, 0.125, 0.028), vec3(0.14, 0.25, 0.05), n1);
	grass = mix(grass, vec3(0.34, 0.31, 0.12), smoothstep(0.5, 0.82, macro) * 0.38 + smoothstep(0.62, 0.9, n2) * 0.18);
	grass = mix(grass, vec3(0.04, 0.09, 0.035), smoothstep(0.58, 0.86, n3) * 0.45);
	grass *= 0.74 + 0.46 * fine;
	// blade streaks: two stretched noise lookups read as mown / lying grass up close
	float blade = texture(noise_b, p * vec2(7.0, 1.9)).r * texture(noise_b, p.yx * vec2(6.3, 2.2) + 0.41).r;
	grass *= 0.62 + 1.5 * blade;

	// forest floor: pine needles, leaf litter and moss under the canopy
	vec3 litter = mix(vec3(0.15, 0.1, 0.055), vec3(0.27, 0.19, 0.1), n2);
	litter = mix(litter, vec3(0.08, 0.11, 0.045), smoothstep(0.52, 0.8, n3) * 0.55);
	litter *= 0.72 + 0.5 * grain;
	float forest = smoothstep(0.15, 0.75, m.a + (n3 - 0.5) * 0.45);

	// compacted dirt road with gravel and darker damp patches
	vec3 dirt = mix(vec3(0.2, 0.15, 0.1), vec3(0.13, 0.1, 0.065), n2);
	dirt *= 0.84 + 0.28 * grain;
	dirt = mix(dirt, vec3(0.34, 0.32, 0.29), step(0.8, grain) * 0.4);
	vec3 mud = mix(vec3(0.1, 0.08, 0.055), vec3(0.16, 0.12, 0.08), n2);

	float d = smoothstep(0.3, 0.7, clamp(m.r + (n2 - 0.5) * 0.45, 0.0, 1.0));
	float trod = smoothstep(0.25, 0.75, clamp(m.g + (n3 - 0.5) * 0.5, 0.0, 1.0));
	float wet = smoothstep(0.2, 0.8, m.b);
	float puddle = smoothstep(0.7, 0.78, n3) * smoothstep(0.75, 0.95, m.r) * (1.0 - wet);

	// scanned detail at two scales (2.1 m and 7.7 m repeats, rotated) hides tiling
	vec2 q = vec2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8);
	vec3 sg = texture(scan_grass, p / 2.1).rgb * 0.6 + texture(scan_grass, q / 7.7).rgb * 0.4;
	vec3 sf = texture(scan_forest, p / 2.1).rgb * 0.6 + texture(scan_forest, q / 7.7).rgb * 0.4;
	vec3 sg_n = sg / vec3(0.239, 0.22, 0.08);
	vec3 sf_n = sf / vec3(0.331, 0.305, 0.111);
	grass = mix(grass, grass * mix(vec3(dot(sg_n, vec3(0.33))), sg_n, 0.55), scan_on);
	litter = mix(litter, litter * mix(vec3(dot(sf_n, vec3(0.33))), sf_n, 0.5), scan_on);
	float sd = dot(sf_n, vec3(0.33));
	dirt = mix(dirt, dirt * sd * 1.05, scan_on);
	mud = mix(mud, mud * sd, scan_on);
	vec3 col = mix(grass, litter, forest);
	// scattered wildflowers in open meadow (white clover / yellow buttercup)
	float fl = texture(noise_a, p * 5.3 + 0.7).r;
	float flower = smoothstep(0.80, 0.84, fl) * (1.0 - forest) * smoothstep(0.35, 0.6, n1);
	col = mix(col, mix(vec3(0.85, 0.84, 0.72), vec3(0.9, 0.72, 0.12), step(0.5, n2)), flower * 0.8);
	col = mix(col, mix(col, dirt, 0.6), trod);
	col = mix(col, dirt, d);
	col = mix(col, mud, wet);
	col *= 1.0 - puddle * 0.45;
	ALBEDO = col;
	ROUGHNESS = mix(mix(0.96, 0.85, d), 0.35, max(wet * 0.6, puddle));
	vec3 nA = texture(nrm, p * 0.35).rgb;
	vec3 nB = texture(nrm, p * 1.6 + 0.3).rgb;
	// Blend signed tangent normals, then encode back to texture space.
	vec3 blended = normalize(mix(nA * 2.0 - 1.0, nB * 2.0 - 1.0, 0.45));
	if (scan_on > 0.5) {
		float open = (1.0 - forest) * (1.0 - d);
		vec3 sn = mix(texture(scan_forest_n, p / 2.1).rgb, texture(scan_grass_n, p / 2.1).rgb, open) * 2.0 - 1.0;
		blended = normalize(vec3(blended.xy * 0.5 + sn.xy * 1.5, blended.z));
		ROUGHNESS = mix(ROUGHNESS, ROUGHNESS * (0.7 + 0.45 * texture(scan_grass_r, p / 2.1).r), 1.0 - max(wet, puddle));
	}
	NORMAL_MAP = blended * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(scan_on > 0.5 ? 1.1 : 0.85, 0.15, max(wet, puddle));
	AO = 0.82 + 0.18 * fine;
	AO_LIGHT_AFFECT = 0.4;
}
"""


static func ground_material(mask: Texture2D, map_size: float) -> ShaderMaterial:
	var sh := M.shader(GROUND_SHADER)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("mask", mask)
	m.set_shader_parameter("noise_a", _noise(0.02, 11))
	m.set_shader_parameter("noise_b", _noise(0.05, 23))
	m.set_shader_parameter("nrm", M.normal_tex(0.06, 7, 6.0))
	m.set_shader_parameter("map_size", map_size)
	if M.pbr("dirt_grass_color") != null and M.pbr("forest_floor_color") != null:
		m.set_shader_parameter("scan_grass", M.pbr("dirt_grass_color"))
		m.set_shader_parameter("scan_forest", M.pbr("forest_floor_color"))
		m.set_shader_parameter("scan_grass_n", M.pbr("dirt_grass_normal"))
		m.set_shader_parameter("scan_forest_n", M.pbr("forest_floor_normal"))
		m.set_shader_parameter("scan_grass_r", M.pbr("dirt_grass_rough"))
		m.set_shader_parameter("scan_on", 1.0)
	return m


# ------------------------------------------------------------------ foliage / fade

## Shared code: top-down see-through. Fragments above the player's head
## within fade_out of fade_center are screen-door dithered away.
const FADE_FUNCS := """
uniform vec3 fade_center = vec3(0.0, -1000.0, 0.0);
uniform float fade_in = 0.0;
uniform float fade_out = 0.0;
uniform float fade_min_h = 2.1;
// camera position: cut-outs fade to solid far away so distant trees don't shimmer
uniform vec3 view_pos = vec3(0.0, 0.0, 0.0);
varying vec3 wpos;
float dither_hash(vec2 p) { return fract(52.9829189 * fract(dot(floor(p), vec2(0.06711056, 0.00583715)))); }
void fade_clip(vec2 fragcoord) {
	if (fade_out > 0.0 && wpos.y > fade_center.y + fade_min_h) {
		float d = length(wpos.xz - fade_center.xz);
		float k = smoothstep(0.3, 0.7, 1.0 - smoothstep(fade_in, fade_out, d));   // narrow rim
		if (dither_hash(fragcoord) < k * 1.04) discard;   // fully open inside, dithered only across the rim
	}
}
"""

const FOLIAGE_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.2, 0.35, 0.12);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float sway = 0.05;
// local-space crown centre: normals are bent away from it so the canopy
// shades like one soft volume instead of hard facets
uniform vec3 crown_center = vec3(0.0, 0.65, 0.0);
uniform float round_normals = 0.0;
uniform float clump_scale = 2.2;
// leaf cut-out: 0 = solid; higher punches more gaps between leaf clusters
uniform float cutout = 0.0;
uniform float leaf_scale = 0.26;
%s
varying vec3 icol;
varying float ao;
varying float edge;
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize(mix(NORMAL, normalize(VERTEX - crown_center + vec3(0.0001)), round_normals));
	float h = max(VERTEX.y, 0.0);
	float s = sin(TIME * 1.1 + w.x * 0.21 + w.z * 0.17) + 0.4 * sin(TIME * 2.7 + w.z * 0.5);
	VERTEX.x += s * sway * h;
	VERTEX.z += s * sway * 0.6 * h;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	icol = COLOR.rgb;
	ao = COLOR.a;
	edge = UV.x;
}
void fragment() {
	fade_clip(FRAGCOORD.xy);
	if (cutout > 0.0) {
		// gaps between leaf / needle clusters; branch tips (edge = 1) are the most ragged
		float l1 = textureLod(noise, wpos.xz * leaf_scale + wpos.yy * (leaf_scale * 0.83), 1.5).r;
		float l2 = textureLod(noise, wpos.zy * (leaf_scale * 1.7) + 3.7, 1.5).r;
		float near = 1.0 - smoothstep(38.0, 75.0, distance(wpos, view_pos));
		if (l1 * 0.7 + l2 * 0.3 < cutout * mix(0.74, 1.2, edge) * near) discard;
	}
	float n = texture(noise, wpos.xz * 0.35 + vec2(wpos.y * 0.3)).r;
	float n2 = texture(noise, wpos.xy * 1.7 + wpos.zz * 0.9).r;
	// leaf / needle clumps: brighter tufts with dark gaps between them
	float c = texture(noise, wpos.xz * clump_scale + wpos.yy * (clump_scale * 0.7)).r;
	float clump = smoothstep(0.28, 0.72, c);
	vec3 col = base_color * icol * (0.7 + 0.45 * n) * (0.88 + 0.25 * n2);
	col *= mix(0.42, 1.16, clump);
	col = mix(col, col * vec3(1.25, 1.18, 0.7), smoothstep(0.55, 0.9, n) * 0.4);   // sun-bleached clusters
	col *= mix(0.8, 1.12, edge);                                                    // fresh, lighter growth at the tips
	ALBEDO = col;
	ROUGHNESS = 0.82;
	SPECULAR = 0.3;
	BACKLIGHT = base_color * vec3(1.3, 1.5, 0.6) * 0.75 * clump;                    // light glowing through leaves
	AO = mix(0.35, 1.0, ao) * (0.75 + 0.25 * clump);
	AO_LIGHT_AFFECT = 0.55;
}
"""

const SOLID_FADE_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 base_color : source_color = vec3(0.4, 0.3, 0.2);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float noise_scale = 1.5;
uniform float roughness = 0.85;
// > 0: overlapping shingle / canvas rows per metre of height
uniform float rows = 0.0;
%s
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	fade_clip(FRAGCOORD.xy);
	float n = texture(noise, (wpos.xz + wpos.yy) * noise_scale).r;
	vec3 col = base_color * (0.75 + 0.45 * n);
	if (rows > 0.0) {
		float r = wpos.y * rows;
		float row = floor(r);
		float along = (abs(NORMAL.x) > abs(NORMAL.z) ? wpos.z : wpos.x) * 2.6 + row * 0.37;
		float tile = fract(sin(dot(vec2(row, floor(along)), vec2(12.9898, 78.233))) * 43758.5453);
		col *= 0.78 + 0.34 * tile;                                   // every shingle weathers differently
		col *= mix(0.55, 1.0, smoothstep(0.0, 0.16, fract(r)));      // shadow under each overlapping row
		col *= mix(0.7, 1.0, smoothstep(0.0, 0.06, fract(along)));   // gaps between shingles
	}
	ALBEDO = col;
	ROUGHNESS = roughness;
}
"""


static func foliage_material(color: Color, sway: float = 0.05) -> ShaderMaterial:
	var sh := M.shader(FOLIAGE_SHADER % FADE_FUNCS)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("base_color", color)
	m.set_shader_parameter("noise", _noise(0.08, 31))
	m.set_shader_parameter("sway", sway)
	fade_materials.append(m)
	return m


## Foliage whose normals are rounded around a local crown `center`.
## `cut` > 0 punches leaf gaps (see FOLIAGE_SHADER).
static func canopy_material(color: Color, sway: float, center: Vector3, round_amt: float = 0.6, clump: float = 2.2,
		cut: float = 0.0, leaf: float = 0.26) -> ShaderMaterial:
	var m := foliage_material(color, sway)
	m.set_shader_parameter("cutout", cut)
	m.set_shader_parameter("leaf_scale", leaf)
	m.set_shader_parameter("crown_center", center)
	m.set_shader_parameter("round_normals", round_amt)
	m.set_shader_parameter("clump_scale", clump)
	return m


## Roofs, tents and tower tops: solid but see-through around the player.
static func fade_material(color: Color, noise_scale: float = 1.5, roughness: float = 0.85) -> ShaderMaterial:
	var sh := M.shader(SOLID_FADE_SHADER % FADE_FUNCS)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("base_color", color)
	m.set_shader_parameter("noise", _noise(0.06, 41))
	m.set_shader_parameter("noise_scale", noise_scale)
	m.set_shader_parameter("roughness", roughness)
	fade_materials.append(m)
	return m


## Shingled roof (fades around the player like fade_material).
static func roof_material(color: Color) -> ShaderMaterial:
	var m := fade_material(color, 2.5, 0.9)
	m.set_shader_parameter("rows", 3.2)
	return m


## Camera position for distance-based effects (leaf cut-outs).
static func set_view(pos: Vector3) -> void:
	for m in fade_materials:
		if is_instance_valid(m):
			m.set_shader_parameter("view_pos", pos)


static func set_fade(center: Vector3, r_in: float, r_out: float) -> void:
	for m in fade_materials:
		if is_instance_valid(m):
			m.set_shader_parameter("fade_center", center)
			m.set_shader_parameter("fade_in", r_in)
			m.set_shader_parameter("fade_out", r_out)


# ------------------------------------------------------------------ grass

const GRASS_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform vec3 tip : source_color = vec3(0.25, 0.33, 0.12);
uniform vec3 dry_tip : source_color = vec3(0.5, 0.45, 0.25);
uniform vec3 root : source_color = vec3(0.09, 0.13, 0.045);
varying float hgt;
varying float dry;
varying vec3 icol;
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	hgt = clamp(VERTEX.y / 0.5, 0.0, 1.0);
	float gust = 0.6 + 0.4 * sin(TIME * 0.6 + w.x * 0.05 + w.z * 0.03);
	float s = (sin(TIME * 1.8 + w.x * 0.4 + w.z * 0.3) * 0.07 + sin(TIME * 4.1 + w.x * 1.3) * 0.015) * gust;
	VERTEX.x += s * hgt * hgt;
	VERTEX.z += s * 0.5 * hgt * hgt;
	// patches of dry, straw-coloured grass
	vec2 q = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xz;
	dry = smoothstep(0.2, 0.9, 0.5 + 0.35 * sin(q.x * 0.071 + 1.3) * sin(q.y * 0.057 - 0.4) + 0.25 * sin(q.x * 0.21 + q.y * 0.17));
	icol = COLOR.rgb;
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	vec3 t = mix(tip, dry_tip, dry * 0.7);
	ALBEDO = mix(root, t, smoothstep(0.0, 0.85, hgt)) * icol;
	ROUGHNESS = 0.78;
	SPECULAR = 0.25;
	BACKLIGHT = vec3(0.16, 0.2, 0.06) * hgt;
	AO = mix(0.72, 1.0, hgt);
	AO_LIGHT_AFFECT = 0.6;
}
"""


static func grass_material() -> ShaderMaterial:
	var sh := M.shader(GRASS_SHADER)
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


## One tuft: a clump of thin, curved, tapered blades of mixed height.
## `blades` / `width`: the dense fill layer uses a lighter tuft (fewer, wider blades: a third of the triangles).
static func grass_tuft_mesh(seed_value: int = 5, blades: int = 26, width: float = 1.0) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# many thin blades (4-9 mm wide) instead of a few broad ones
	for i in blades:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 0.24
		var base := Vector3(cos(a) * r, 0, sin(a) * r)
		var face := rng.randf() * TAU
		var side := Vector3(cos(face), 0, sin(face)) * rng.randf_range(0.004, 0.009) * width
		var h := rng.randf_range(0.1, 0.4) * (1.25 if i % 7 == 0 else 1.0)
		var lean := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.04, 0.22) * h * 2.0
		var mid := base + lean * 0.3 + Vector3(0, h * 0.55, 0)
		var tip := base + lean + Vector3(0, h, 0)
		var shade := rng.randf_range(0.78, 1.15)
		st.set_color(Color(shade, shade, shade * rng.randf_range(0.9, 1.05)))
		st.set_normal(Vector3.UP)
		for v in [base - side, base + side, mid + side * 0.7, base - side, mid + side * 0.7, mid - side * 0.7,
				mid - side * 0.7, mid + side * 0.7, tip]:
			st.add_vertex(v)
	return st.commit()


## Fern: a rosette of arching, tapered fronds (uses the grass material).
static func fern_mesh(seed_value: int = 21) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 8:
		var a := TAU * i / 8.0 + rng.randf_range(-0.25, 0.25)
		var dir := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a))
		var ln := rng.randf_range(0.38, 0.6)
		var arch := rng.randf_range(0.22, 0.36)
		var shade := rng.randf_range(0.6, 0.9)
		st.set_color(Color(shade * 0.75, shade, shade * 0.6))
		st.set_normal(Vector3.UP)
		var prev_c := Vector3.ZERO
		var prev_w := 0.0
		for k in range(1, 6):
			var t := k / 5.0
			var c := dir * ln * t + Vector3.UP * arch * sin(t * PI * 0.85)
			var w := 0.085 * sin(t * PI) + 0.004
			for v in [prev_c - side * prev_w, prev_c + side * prev_w, c + side * w,
					prev_c - side * prev_w, c + side * w, c - side * w]:
				st.add_vertex(v)
			prev_c = c
			prev_w = w
	return st.commit()


## Wildflower: thin stem with a small crossed blossom. Vertex colour marks
## stem (dark) vs petals (white) so the instance colour tints the blossom.
static func flower_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var h := 0.3
	st.set_color(Color(0.16, 0.3, 0.08))
	for v in [Vector3(-0.006, 0, 0), Vector3(0.006, 0, 0), Vector3(0.006, h, 0), Vector3(-0.006, 0, 0), Vector3(0.006, h, 0), Vector3(-0.006, h, 0)]:
		st.add_vertex(v)
	st.set_color(Color(1, 1, 1))
	var r := 0.032
	var top := Vector3(0, h + 0.012, 0)
	for k in 6:
		var a0 := TAU * k / 6.0
		var a1 := TAU * (k + 1) / 6.0
		for v in [top, Vector3(cos(a0) * r, h, sin(a0) * r), Vector3(cos(a1) * r, h, sin(a1) * r)]:
			st.add_vertex(v)
	return st.commit()


static func flower_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.8
	m.backlight_enabled = true
	m.backlight = Color(0.3, 0.3, 0.25)
	return m


# ------------------------------------------------------------------ trees

## Adds a triangle whose front face (Godot: clockwise) faces `out`.
## `ea/eb/ec` = edge factor per vertex (0 trunk side .. 1 branch tip), stored in UV.x.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out: Vector3, ca: Color, cb: Color, cc: Color,
		ea: float = 0.5, eb: float = 0.5, ec: float = 0.5) -> void:
	var n := (b - a).cross(c - a)
	if n.dot(out) > 0.0:
		var t := b
		b = c
		c = t
		var tc := cb
		cb = cc
		cc = tc
		var te := eb
		eb = ec
		ec = te
		n = -n
	n = -n.normalized()
	st.set_normal(n)
	st.set_color(ca)
	st.set_uv(Vector2(ea, 0.0))
	st.add_vertex(a)
	st.set_color(cb)
	st.set_uv(Vector2(eb, 0.0))
	st.add_vertex(b)
	st.set_color(cc)
	st.set_uv(Vector2(ec, 0.0))
	st.add_vertex(c)


## Pine crown, unit height (0..1): eight whorls of drooping, ragged branch
## skirts with a darker hollow underside. Vertex alpha carries occlusion.
static func pine_crown_mesh(seed_value: int = 3, radial: float = 1.0) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers := 12
	var seg := 16
	for t in tiers:
		var f := float(t) / float(tiers - 1)
		var base_y := lerpf(0.17, 0.88, f)
		var height := lerpf(0.2, 0.12, f)
		var rad := lerpf(0.44, 0.06, pow(f, 0.85)) * rng.randf_range(0.86, 1.1) * radial
		var apex := Vector3(rng.randf_range(-0.012, 0.012), base_y + height, rng.randf_range(-0.012, 0.012))
		var under := Vector3(0, base_y + height * 0.4, 0)
		var rot := rng.randf() * TAU
		var ring: Array = []
		for i in seg:
			var a := rot + TAU * i / seg
			# alternate long branch tips and short gaps for a ragged silhouette
			var rr := rad * (rng.randf_range(0.95, 1.18) if i % 2 == 0 else rng.randf_range(0.66, 0.84))
			var droop := rr * rng.randf_range(0.1, 0.28)
			ring.append(Vector3(cos(a) * rr, base_y - droop, sin(a) * rr))
		var occ := lerpf(0.55, 1.0, f)   # lower whorls sit in the shade of the upper ones
		var c_apex := Color(1.0, 1.0, 1.0, occ * 0.8)
		var c_tip := Color(1.05, 1.05, 0.95, occ)
		var c_under := Color(0.55, 0.55, 0.55, occ * 0.35)
		for i in seg:
			var p0: Vector3 = ring[i]
			var p1: Vector3 = ring[(i + 1) % seg]
			var mid := (p0 + p1) * 0.5
			var side := Vector3(mid.x, 0.0, mid.z).normalized()
			_tri(st, p0, p1, apex, side + Vector3.UP * 0.6, c_tip, c_tip, c_apex, 1.0, 1.0, 0.0)
			_tri(st, p0, p1, under, side - Vector3.UP * 0.8, c_tip, c_tip, c_under, 1.0, 1.0, 0.25)
	return st.commit()


## Appends `src` transformed by `xf`, pushing each vertex away from `center`
## by 3D noise for a lumpy, leafy outline. Shared positions move together,
## so seams stay closed. Vertex alpha = occlusion (dark low / inside).
static func _lumpy(st: SurfaceTool, src: PrimitiveMesh, xf: Transform3D, center: Vector3, amount: float, noise: FastNoiseLite, shade_low: float) -> void:
	var arr := src.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var moved := PackedVector3Array()
	var cols := PackedColorArray()
	moved.resize(verts.size())
	cols.resize(verts.size())
	for i in verts.size():
		var v: Vector3 = xf * verts[i]
		var dir := v - center
		var l := maxf(dir.length(), 0.0001)
		dir /= l
		v += dir * noise.get_noise_3dv(v * 9.0) * amount
		moved[i] = v
		var up := clampf((v.y - center.y) / 0.35 * 0.5 + 0.5, 0.0, 1.0)
		cols[i] = Color(1, 1, 1, lerpf(shade_low, 1.0, up))
	for k in range(0, idx.size(), 3):
		var a := moved[idx[k]]
		var b := moved[idx[k + 1]]
		var c := moved[idx[k + 2]]
		_tri(st, a, b, c, (a + b + c) / 3.0 - center, cols[idx[k]], cols[idx[k + 1]], cols[idx[k + 2]])


static func _leaf_noise(seed_value: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_value
	n.frequency = 0.35
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_octaves = 3
	return n


## Broadleaf crown: a lumpy cluster of leafy masses around y 0.5..1.
static func broad_crown_mesh(seed_value: int = 4) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var noise := _leaf_noise(seed_value)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3(0, 0.72, 0)
	var blobs := [[Vector3(0, 0.72, 0), 0.3], [Vector3(0.17, 0.63, 0.06), 0.22], [Vector3(-0.16, 0.66, -0.07), 0.23],
			[Vector3(0.04, 0.86, -0.12), 0.2], [Vector3(-0.06, 0.6, 0.18), 0.2], [Vector3(0.1, 0.84, 0.13), 0.18]]
	for i in 8:
		var a := rng.randf() * TAU
		var e := rng.randf_range(-0.3, 0.8)
		var d := Vector3(cos(a) * cos(e), sin(e) * 0.7, sin(a) * cos(e)) * rng.randf_range(0.2, 0.3)
		blobs.append([center + d, rng.randf_range(0.11, 0.16)])
	for b in blobs:
		var s := SphereMesh.new()
		s.radius = b[1]
		s.height = float(b[1]) * 1.7
		s.radial_segments = 10
		s.rings = 6
		_lumpy(st, s, Transform3D(Basis.IDENTITY, b[0]), center, 0.09, noise, 0.4)
	return st.commit()


## Rock: a noise-displaced, flat-shaded sphere with a flat buried base.
static func rock_mesh(seed_value: int) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.9
	noise.fractal_octaves = 3
	var s := SphereMesh.new()
	s.radius = 0.5
	s.height = 1.0
	s.radial_segments = 14
	s.rings = 8
	var arr := s.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var moved := PackedVector3Array()
	moved.resize(verts.size())
	for i in verts.size():
		var v := verts[i]
		v *= 1.0 + noise.get_noise_3dv(v * 2.0) * 0.35 + noise.get_noise_3dv(v * 7.0) * 0.08
		v.y = maxf(v.y, -0.12)
		moved[i] = v
	for k in range(0, idx.size(), 3):
		var a := moved[idx[k]]
		var b := moved[idx[k + 1]]
		var c := moved[idx[k + 2]]
		_tri(st, a, b, c, (a + b + c) / 3.0, Color.WHITE, Color.WHITE, Color.WHITE)
	return st.commit()


const ROCK_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 stone : source_color = vec3(0.42, 0.42, 0.39);
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	vec3 an = abs(wnrm);
	vec2 uv = an.y > 0.6 ? wpos.xz : (an.x > an.z ? wpos.zy : wpos.xy);
	float n = texture(noise, uv * 0.45).r;
	float n2 = texture(noise, uv * 2.3 + 0.4).r;
	float n3 = texture(noise, uv * 7.0).r;
	vec3 rock = stone * mix(0.65, 1.15, n) * (0.82 + 0.3 * n3);
	rock = mix(rock, rock * vec3(0.85, 0.8, 0.7), smoothstep(0.55, 0.8, n2) * 0.5);
	rock = mix(rock, vec3(0.75, 0.75, 0.66), step(0.86, n3) * 0.35);
	float moss = smoothstep(0.35, 0.8, wnrm.y + (n2 - 0.5) * 0.7);
	moss *= 1.0 - smoothstep(0.9, 1.6, wpos.y) * 0.6;
	vec3 moss_col = mix(vec3(0.07, 0.12, 0.035), vec3(0.17, 0.22, 0.07), n3);
	ALBEDO = mix(rock, moss_col, moss * 0.85);
	ROUGHNESS = mix(0.78, 0.97, moss);
	AO = smoothstep(-0.05, 0.35, wpos.y) * 0.5 + 0.5;
	AO_LIGHT_AFFECT = 0.5;
	NORMAL_MAP = texture(nrm, uv * 0.9).rgb;
	NORMAL_MAP_DEPTH = 1.2;
}
"""


static func rock_material(color: Color = Color(0.42, 0.42, 0.39)) -> ShaderMaterial:
	var sh := M.shader(ROCK_SHADER)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("noise", _noise(0.05, 57))
	m.set_shader_parameter("nrm", M.normal_tex(0.09, 13, 8.0))
	m.set_shader_parameter("stone", color)
	return m


static func trunk_mesh() -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = 0.45
	c.bottom_radius = 1.0
	c.height = 1.0
	c.radial_segments = 7
	c.rings = 1
	c.cap_top = false
	c.cap_bottom = false
	return c


static func bush_mesh(seed_value: int = 9) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var noise := _leaf_noise(seed_value)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3(0, 0.35, 0)
	for i in 7:
		var s := SphereMesh.new()
		s.radius = rng.randf_range(0.26, 0.46)
		s.height = s.radius * 1.5
		s.radial_segments = 9
		s.rings = 5
		var off := Vector3(rng.randf_range(-0.4, 0.4), 0.28 + rng.randf() * 0.2, rng.randf_range(-0.4, 0.4))
		_lumpy(st, s, Transform3D(Basis.IDENTITY, off), center, 0.12, noise, 0.3)
	return st.commit()

# ------------------------------------------------------------------ leaf cards

const LEAF_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.2, 0.35, 0.12);
uniform sampler2D leaf_tex : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float sway = 0.04;
uniform float spec = 0.4;
uniform float vary = 1.0;   // how far sprays drift toward yellow / deep green
%s
varying vec3 icol;
varying float ao;
varying vec2 rnd;
void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = max(VERTEX.y, 0.0);
	float s = sin(TIME * 1.1 + w.x * 0.21 + w.z * 0.17) + 0.4 * sin(TIME * 2.7 + w.z * 0.5);
	VERTEX.x += s * sway * h;
	VERTEX.z += s * sway * 0.6 * h;
	// each spray of leaves flutters on its own
	VERTEX.y += sin(TIME * 3.3 + UV2.y * 40.0) * 0.004 * UV.y;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	icol = COLOR.rgb;
	ao = COLOR.a;
	rnd = UV2;
}
void fragment() {
	fade_clip(FRAGCOORD.xy);
	vec4 lf = texture(leaf_tex, UV);
	// mip-averaged alpha thins far crowns: relax the cut with distance
	float dist = distance(wpos, view_pos);
	if (lf.a < mix(0.5, 0.2, smoothstep(18.0, 70.0, dist))) discard;
	if (!FRONT_FACING) NORMAL = -NORMAL;   // both sides shade with the crown's volume normal
	float n = texture(noise, wpos.xz * 0.35 + vec2(wpos.y * 0.3)).r;
	vec3 col = base_color * icol * (0.5 + 0.62 * lf.r) * (0.78 + 0.42 * n);
	col = mix(col, col * vec3(1.22, 1.12, 0.6), smoothstep(0.62, 1.0, rnd.x) * 0.5 * vary);    // sun-yellowed sprays
	col = mix(col, col * vec3(0.78, 0.95, 0.9), smoothstep(0.35, 0.0, rnd.x) * 0.45 * vary);   // deep green ones
	ALBEDO = col;
	ROUGHNESS = mix(0.85, 0.58, spec / 0.4);
	SPECULAR = spec;
	BACKLIGHT = base_color * vec3(1.3, 1.5, 0.6) * 0.7;
	AO = mix(0.28, 1.0, ao);
	AO_LIGHT_AFFECT = 0.6;
}
"""

static var _leaf_tex: ImageTexture


## A spray of leaves on a card. A = soft coverage (0.5 at the leaf edge),
## R = tone (per-leaf brightness, midrib, darker margins).
static func leaf_texture() -> ImageTexture:
	if _leaf_tex != null:
		return _leaf_tex
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.6, 0.6, 0.6, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 30:
		var a := rng.randf() * TAU
		var rad := sqrt(rng.randf()) * 0.34
		var c := Vector2(0.5, 0.5) + Vector2(cos(a), sin(a)) * rad
		# leaves point roughly away from the middle of the spray
		var dir := Vector2(cos(a), sin(a)).rotated(rng.randf_range(-0.9, 0.9))
		var half_len := rng.randf_range(0.085, 0.12)
		var half_w := half_len * rng.randf_range(0.36, 0.5)
		var tone := rng.randf_range(0.5, 1.0)
		var x0 := maxi(int((c.x - half_len) * size) - 2, 0)
		var x1 := mini(int((c.x + half_len) * size) + 2, size - 1)
		var y0 := maxi(int((c.y - half_len) * size) - 2, 0)
		var y1 := mini(int((c.y + half_len) * size) + 2, size - 1)
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var q := Vector2((x + 0.5) / size, (y + 0.5) / size) - c
				var u := q.dot(dir) / half_len
				if absf(u) >= 1.0:
					continue
				var v := absf(q.dot(dir.orthogonal()))
				var w := half_w * pow(1.0 - u * u, 0.75) * (1.0 - 0.3 * u)
				var d := v / maxf(w, 0.0001)
				var al := clampf(1.0 - d * 0.5, 0.0, 1.0)
				var old := img.get_pixel(x, y)
				if al > old.a:
					var t := tone * (0.82 + 0.18 * (1.0 - minf(d, 1.0)))
					if v < half_w * 0.07:
						t = minf(t * 1.25, 1.0)
					img.set_pixel(x, y, Color(t, t, t, al))
	img.generate_mipmaps()
	_leaf_tex = ImageTexture.create_from_image(img)
	return _leaf_tex


static var _needle_tex: ImageTexture


static func _stroke(img: Image, a: Vector2, b: Vector2, half_w: float, tone: float) -> void:
	var size := img.get_width()
	var x0 := maxi(int((minf(a.x, b.x) - half_w * 2.0) * size), 0)
	var x1 := mini(int((maxf(a.x, b.x) + half_w * 2.0) * size) + 1, size - 1)
	var y0 := maxi(int((minf(a.y, b.y) - half_w * 2.0) * size), 0)
	var y1 := mini(int((maxf(a.y, b.y) + half_w * 2.0) * size) + 1, size - 1)
	var ab := b - a
	var l2 := maxf(ab.length_squared(), 0.000001)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var q := Vector2((x + 0.5) / size, (y + 0.5) / size)
			var t := clampf((q - a).dot(ab) / l2, 0.0, 1.0)
			var d := q.distance_to(a + ab * t) / half_w
			var al := clampf(1.0 - d * 0.5, 0.0, 1.0)
			if al > img.get_pixel(x, y).a:
				img.set_pixel(x, y, Color(tone, tone, tone, al))


## A conifer bough on a card: stem (v = 0 at the trunk, 1 at the tip), side
## twigs and rows of needles. Same channels as leaf_texture.
static func needle_texture() -> ImageTexture:
	if _needle_tex != null:
		return _needle_tex
	var img := Image.create(256, 256, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.6, 0.6, 0.6, 0.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var twigs: Array = [[Vector2(0.5, 0.0), Vector2(0.5, 0.97)]]
	var k := 0
	var t := 0.06
	while t < 0.88:
		var side := 1.0 if k % 2 == 0 else -1.0
		var from := Vector2(0.5, t)
		var ln := 0.44 * (1.0 - t * 0.8) * rng.randf_range(0.8, 1.1)
		var dir := Vector2(side * 0.78, 0.62).rotated(rng.randf_range(-0.15, 0.15))
		twigs.append([from, from + dir * ln])
		k += 1
		t += rng.randf_range(0.045, 0.07)
	for tw in twigs:
		var a: Vector2 = tw[0]
		var b: Vector2 = tw[1]
		var d := (b - a).normalized()
		var ln := a.distance_to(b)
		var u := 0.0
		while u < ln:
			var at := a + d * u
			for sd in [-1.0, 1.0]:
				var nd := d.rotated(sd * rng.randf_range(0.7, 1.1))
				_stroke(img, at, at + nd * rng.randf_range(0.026, 0.04), 0.0042, rng.randf_range(0.55, 1.0))
			u += 0.017
		_stroke(img, a, b, 0.006, 0.35)
	img.generate_mipmaps()
	_needle_tex = ImageTexture.create_from_image(img)
	return _needle_tex


## Pine in three meshes (see _leafy): dark inner cone tiers, drooping boughs of
## needles radiating from every whorl, and the full-size tiers as the shadow caster.
static func pine_set(core_mat: Material, needle_mat: Material, seed_value: int = 3) -> Dictionary:
	var core := pine_crown_mesh(seed_value, 0.7)
	core.surface_set_material(0, core_mat)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 17 + 5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tiers := 19
	for ti in tiers:
		var f := float(ti) / float(tiers - 1)
		var base_y := lerpf(0.15, 0.9, f)
		var rad := lerpf(0.46, 0.07, pow(f, 0.85))
		var n := int(round(lerpf(12.0, 5.0, f)))
		var rot := rng.randf() * TAU
		var occ := lerpf(0.5, 1.0, f)
		for i in n:
			var a := rot + TAU * i / n + rng.randf_range(-0.2, 0.2)
			var dir := Vector3(cos(a), 0, sin(a))
			var ln := rad * rng.randf_range(0.9, 1.2)
			var inner := Vector3(0, base_y + ln * rng.randf_range(0.3, 0.5), 0) + dir * 0.01
			var tip := dir * ln + Vector3(0, base_y - ln * rng.randf_range(0.1, 0.3), 0)
			var along := tip - inner
			var side := along.cross(Vector3.UP).normalized().rotated(along.normalized(), rng.randf_range(-0.35, 0.35)) * ln * 0.42
			var sn := (dir * 0.6 + Vector3.UP * 0.8).normalized()
			var p := [inner - side, inner + side, tip + side, tip - side]
			var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
			var rnd := Vector2(rng.randf(), rng.randf())
			for q in [0, 1, 2, 0, 2, 3]:
				st.set_normal(sn)
				st.set_color(Color(1, 1, 1, occ * (0.55 if q < 2 and q != 2 else 1.0)))
				st.set_uv(uv[q])
				st.set_uv2(rnd)
				st.add_vertex(p[q])
	# the leader: three upright sprays at the very top
	for i in 3:
		var a := PI * i / 3.0
		var side := Vector3(cos(a), 0, sin(a)) * 0.05
		var lo := Vector3(0, 0.86, 0)
		var hi := Vector3(0, 1.02, 0)
		var p := [lo - side, lo + side, hi + side, hi - side]
		var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for q in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_color(Color(1, 1, 1, 1))
			st.set_uv(uv[q])
			st.set_uv2(Vector2(0.5, 0.3 * i))
			st.add_vertex(p[q])
	var leaf := st.commit()
	leaf.surface_set_material(0, needle_mat)
	return {"core": core, "leaf": leaf, "shadow": pine_crown_mesh(seed_value)}


static func leaf_material(color: Color, sway: float = 0.04, tex: Texture2D = null, vary: float = 1.0) -> ShaderMaterial:
	var sh := M.shader(LEAF_SHADER % FADE_FUNCS)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("base_color", color)
	m.set_shader_parameter("vary", vary)
	m.set_shader_parameter("leaf_tex", tex if tex != null else leaf_texture())
	m.set_shader_parameter("noise", _noise(0.08, 31))
	m.set_shader_parameter("sway", sway)
	fade_materials.append(m)
	return m


static func _card(st: SurfaceTool, c: Vector3, n: Vector3, half: float, roll: float, shade_n: Vector3, col: Color, rnd: Vector2) -> void:
	var t := n.cross(Vector3.UP)
	if t.length() < 0.01:
		t = Vector3.RIGHT
	t = t.normalized().rotated(n, roll) * half
	var b := n.cross(t).normalized() * half
	var p := [c - t - b, c + t - b, c + t + b, c - t + b]
	var uv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for k in [0, 1, 2, 0, 2, 3]:
		st.set_normal(shade_n)
		st.set_color(col)
		st.set_uv(uv[k])
		st.set_uv2(rnd)
		st.add_vertex(p[k])


## Leaf sprays scattered over the shells of `blobs` ([centre, radius] pairs).
static func _leaf_shell(st: SurfaceTool, rng: RandomNumberGenerator, blobs: Array, center: Vector3, density: float, half: float, reach: float) -> void:
	for b in blobs:
		var pos: Vector3 = b[0]
		var r: float = b[1]
		var count := int(density * r * r)
		for k in count:
			var y := rng.randf_range(-0.9, 1.0)
			var a := rng.randf() * TAU
			var hr := sqrt(maxf(1.0 - y * y, 0.0))
			var dir := Vector3(cos(a) * hr, y, sin(a) * hr)
			var p := pos + dir * r * Vector3(1.0, 0.82, 1.0) * (1.08 - 0.5 * rng.randf() * rng.randf())
			var n := (dir + Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.2, 0.7), rng.randf_range(-0.6, 0.6))).normalized()
			var out := p - center
			var depth := clampf(out.length() / reach, 0.0, 1.0)
			var low := clampf((p.y - center.y) / reach * 0.5 + 0.6, 0.0, 1.0)
			var occ := lerpf(0.36, 1.0, depth * depth) * lerpf(0.72, 1.0, low)
			var sn := (out.normalized() * 0.7 + dir * 0.3 + Vector3.UP * 0.15).normalized()
			_card(st, p, n, half * rng.randf_range(0.8, 1.25), rng.randf() * TAU, sn, Color(1, 1, 1, occ), Vector2(rng.randf(), rng.randf()))


## Crown in three meshes: `core`, a dark inner mass that keeps the crown opaque;
## `leaf`, the sprays wrapped around it (not shadow casters: thousands of cut-out
## cards in every shadow cascade cost too much); and `shadow`, a full-size lumpy
## stand-in drawn only into the shadow maps.
static func _leafy(blobs: Array, center: Vector3, seed_value: int, core_mat: Material, leaf_mat: Material, density: float, half: float, reach: float) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 31 + 7
	var noise := _leaf_noise(seed_value)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in blobs:
		var s := SphereMesh.new()
		s.radius = float(b[1]) * 0.6
		s.height = float(b[1]) * 1.0
		s.radial_segments = 8
		s.rings = 4
		_lumpy(st, s, Transform3D(Basis.IDENTITY, b[0]), center, 0.05, noise, 0.3)
	var core := st.commit()
	core.surface_set_material(0, core_mat)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_leaf_shell(st, rng, blobs, center, density, half, reach)
	var leaf := st.commit()
	leaf.surface_set_material(0, leaf_mat)
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in blobs:
		var s := SphereMesh.new()
		s.radius = float(b[1])
		s.height = float(b[1]) * 1.7
		s.radial_segments = 8
		s.rings = 4
		_lumpy(st, s, Transform3D(Basis.IDENTITY, b[0]), center, 0.09, noise, 0.4)
	return {"core": core, "leaf": leaf, "shadow": st.commit()}


## Broadleaf crown (unit space, y 0.5..1): a domed main mass with side boughs.
static func leafy_crown_mesh(seed_value: int, core_mat: Material, leaf_mat: Material) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var center := Vector3(0, 0.72, 0)
	var blobs := [[Vector3(0, 0.74, 0), 0.25], [Vector3(0.03, 0.9, -0.03), 0.17]]
	var rot := rng.randf() * TAU
	for i in 6:
		var a := rot + TAU * i / 6.0 + rng.randf_range(-0.3, 0.3)
		var d := rng.randf_range(0.2, 0.29)
		blobs.append([Vector3(cos(a) * d, rng.randf_range(0.58, 0.76), sin(a) * d), rng.randf_range(0.14, 0.2)])
	for i in 5:
		var a := rng.randf() * TAU
		var d := rng.randf_range(0.08, 0.22)
		blobs.append([Vector3(cos(a) * d, rng.randf_range(0.8, 0.95), sin(a) * d), rng.randf_range(0.1, 0.14)])
	return _leafy(blobs, center, seed_value, core_mat, leaf_mat, 2300.0, 0.066, 0.42)


static func leafy_bush_mesh(seed_value: int, core_mat: Material, leaf_mat: Material) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var blobs: Array = []
	for i in 7:
		blobs.append([Vector3(rng.randf_range(-0.4, 0.4), 0.28 + rng.randf() * 0.2, rng.randf_range(-0.4, 0.4)), rng.randf_range(0.26, 0.46)])
	return _leafy(blobs, Vector3(0, 0.3, 0), seed_value, core_mat, leaf_mat, 300.0, 0.17, 0.8)


# ------------------------------------------------------------------ building materials

## Shared: world-space UVs on the dominant face (u across, v up; top faces use xz).
const FACE_UV := """
varying vec3 wp;
varying vec3 wn;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
vec2 face_uv() {
	vec3 an = abs(wn);
	return an.y > 0.6 ? wp.xz : (an.x > an.z ? vec2(wp.z, wp.y) : vec2(wp.x, wp.y));
}
float hash1(float x) { return fract(sin(x * 91.7) * 43758.5453); }

// scanned micro surface (ambientCG): tinted luminance detail, normal, roughness
uniform sampler2D pbr_d : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pbr_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D pbr_r : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float pbr_tile = 1.5;
uniform float pbr_on = 0.0;
float micro_detail(vec2 uv) {
	// two scales so the repeat never reads at a distance
	float a = texture(pbr_d, uv / pbr_tile).r;
	float b = texture(pbr_d, uv / (pbr_tile * 3.7) + 0.37).r;
	return mix(1.0, (a * 0.65 + b * 0.35) / 0.75, pbr_on);
}
float micro_rough(vec2 uv, float base) {
	return mix(base, clamp(base * (0.55 + 0.6 * texture(pbr_r, uv / pbr_tile).r), 0.05, 1.0), pbr_on);
}
// tangent frame of the face projection, for NORMAL_MAP on any wall / floor
void face_frame(mat4 view, out vec3 t, out vec3 b) {
	vec3 an = abs(wn);
	vec3 wt = an.y > 0.6 ? vec3(1.0, 0.0, 0.0) : (an.x > an.z ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0));
	vec3 wb = an.y > 0.6 ? vec3(0.0, 0.0, -1.0) : vec3(0.0, 1.0, 0.0);
	t = normalize((view * vec4(wt, 0.0)).xyz);
	b = normalize((view * vec4(wb, 0.0)).xyz);
}
"""

## Sawn timber: individual boards with their own tone, long grain, knots and dark seams.
const PLANK_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.42, 0.32, 0.22);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float board = 0.19;
%s
void fragment() {
	vec2 uv = face_uv();
	float bi = floor(uv.x / board);
	float bf = fract(uv.x / board);
	float h = hash1(bi);
	float grain = texture(noise, vec2(uv.x * 1.1 + h * 7.0, uv.y * 0.11)).r;
	float knots = texture(noise, uv * 0.55 + h * 3.0).r;
	vec3 col = base_color * (0.7 + 0.45 * h) * (0.72 + 0.56 * grain);
	col = mix(col, col * 0.4, smoothstep(0.76, 0.85, knots) * 0.55);
	col = mix(col, col * vec3(0.8, 0.85, 0.8), smoothstep(0.55, 0.9, texture(noise, uv * 0.07).r) * 0.35);   // grey weathering
	float seam = smoothstep(0.0, 0.04, bf) * smoothstep(0.0, 0.04, 1.0 - bf);
	col *= mix(0.3, 1.0, seam);
	// real sawn-wood grain along each board (texture boards run across, so swap axes)
	vec2 muv = vec2(uv.y + h * 3.1, uv.x);
	ALBEDO = col * micro_detail(muv);
	ROUGHNESS = micro_rough(muv, 0.86);
	SPECULAR = 0.25;
	AO = mix(0.55, 1.0, seam);
	AO_LIGHT_AFFECT = 0.5;
	if (pbr_on > 0.5) {
		vec3 t; vec3 b;
		face_frame(VIEW_MATRIX, t, b);
		TANGENT = b; BINORMAL = -t;
		NORMAL_MAP = texture(pbr_n, muv / pbr_tile).rgb;
		NORMAL_MAP_DEPTH = 1.1;
	}
}
"""

## Cast concrete: formwork panel lines, tie holes, rain streaks and blotchy curing.
const CONCRETE_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.5, 0.5, 0.48);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
%s
void fragment() {
	vec2 uv = face_uv();
	bool wall = abs(wn.y) <= 0.6;
	float n = texture(noise, uv * 0.16).r;
	float fine = texture(noise, uv * 1.5).r;
	vec3 col = base_color * (0.78 + 0.34 * n) * (0.9 + 0.2 * fine);
	vec2 pg = uv / vec2(1.25, 0.62);
	vec2 pf = fract(pg);
	float line = min(min(pf.x, 1.0 - pf.x) * 1.25, min(pf.y, 1.0 - pf.y) * 0.62);
	col *= mix(0.68, 1.0, smoothstep(0.0, 0.014, line));
	float tie = length((pf - vec2(0.12, 0.5)) * vec2(1.25, 0.62));
	col *= mix(0.55, 1.0, smoothstep(0.018, 0.03, tie));
	if (wall) {
		float streak = texture(noise, vec2(uv.x * 0.9, uv.y * 0.045)).r;
		col *= 1.0 - smoothstep(0.55, 0.8, streak) * 0.25;
	}
	ALBEDO = col * micro_detail(uv);
	ROUGHNESS = micro_rough(uv, 0.93);
	SPECULAR = 0.2;
	if (pbr_on > 0.5) {
		vec3 t; vec3 b;
		face_frame(VIEW_MATRIX, t, b);
		TANGENT = t; BINORMAL = b;
		NORMAL_MAP = texture(pbr_n, uv / pbr_tile).rgb;
		NORMAL_MAP_DEPTH = 1.2;
	}
}
"""

## HESCO bastion: tan geotextile behind galvanised weld mesh, gravel fill on top.
const HESCO_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.52, 0.47, 0.35);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
%s
void fragment() {
	vec2 uv = face_uv();
	float n = texture(noise, uv * 0.45).r;
	float fine = texture(noise, uv * 2.6).r;
	if (wn.y > 0.6) {
		// open top: packed earth and gravel
		vec3 dirt = mix(vec3(0.3, 0.25, 0.18), vec3(0.45, 0.4, 0.31), n) * (0.75 + 0.5 * fine);
		ALBEDO = mix(dirt, vec3(0.55, 0.54, 0.5), step(0.72, fine) * 0.6);
		ROUGHNESS = 0.97;
	} else {
		// bulging, wrinkled fabric
		vec3 col = base_color * (0.74 + 0.4 * n) * (0.92 + 0.16 * fine);
		col *= mix(0.8, 1.05, smoothstep(0.0, 0.5, fract(uv.y / 0.72)));     // sag shadow per course
		vec2 g = fract(uv / 0.076);
		float wx = 1.0 - smoothstep(0.0, 0.085, min(g.x, 1.0 - g.x));
		float wy = 1.0 - smoothstep(0.0, 0.085, min(g.y, 1.0 - g.y));
		float wire = max(wx, wy);
		ALBEDO = mix(col * micro_detail(uv), vec3(0.34, 0.36, 0.36), wire * 0.8);
		METALLIC = wire * 0.7;
		ROUGHNESS = mix(0.95, 0.45, wire);
		if (pbr_on > 0.5) {
			vec3 t; vec3 b;
			face_frame(VIEW_MATRIX, t, b);
			TANGENT = t; BINORMAL = b;
			NORMAL_MAP = texture(pbr_n, uv / pbr_tile).rgb;
			NORMAL_MAP_DEPTH = 1.0;
		}
	}
}
"""


static func _face_material(code: String, color: Color, noise_seed: int) -> ShaderMaterial:
	var sh := M.shader(code % FACE_UV)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("base_color", color)
	m.set_shader_parameter("noise", _noise(0.05, noise_seed))
	return m


## Hooks a scanned set (assets/pbr) into a shader that includes the micro block.
static func _micro(m: ShaderMaterial, set_name: String, tile: float) -> void:
	if M.pbr(set_name + "_normal") == null:
		return
	m.set_shader_parameter("pbr_d", M.pbr(set_name + "_detail"))
	m.set_shader_parameter("pbr_n", M.pbr(set_name + "_normal"))
	m.set_shader_parameter("pbr_r", M.pbr(set_name + "_rough"))
	m.set_shader_parameter("pbr_tile", tile)
	m.set_shader_parameter("pbr_on", 1.0)


static func plank_material(color: Color, board: float = 0.19) -> ShaderMaterial:
	var m := _face_material(PLANK_SHADER, color, 61)
	m.set_shader_parameter("board", board)
	m.set_meta("surface", "wood")
	_micro(m, "planks", 1.3)
	return m


static func concrete_material(color: Color) -> ShaderMaterial:
	var m := _face_material(CONCRETE_SHADER, color, 67)
	_micro(m, "concrete", 1.7)
	return m


static func hesco_material(color: Color = Color(0.52, 0.47, 0.35)) -> ShaderMaterial:
	var m := _face_material(HESCO_SHADER, color, 73)
	_micro(m, "fabric", 0.35)
	m.set_meta("surface", "dirt")
	return m


# ------------------------------------------------------------------ far hills

const FAR_HILLS_SHADER := """
shader_type spatial;
render_mode diffuse_burley, cull_disabled;
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	// forest canopy seen from far away: dark conifer green, mottled crowns,
	// a few lighter broadleaf / clearing patches
	float n = texture(noise, wpos.xz * 0.004).r;
	float c = texture(noise, wpos.xz * 0.05 + wpos.y * 0.02).r;
	vec3 col = mix(vec3(0.05, 0.085, 0.045), vec3(0.11, 0.15, 0.07), n);
	col *= 0.7 + 0.5 * c;
	col = mix(col, vec3(0.2, 0.22, 0.12), smoothstep(0.72, 0.85, n) * 0.5);
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
}
"""


static func far_hills_material() -> ShaderMaterial:
	var sh := M.shader(FAR_HILLS_SHADER)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("noise", _noise(0.03, 71))
	return m


# ------------------------------------------------------------------ water

const WATER_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, depth_prepass_alpha;
uniform sampler2D nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D flow_noise : filter_linear_mipmap, repeat_enable;
void fragment() {
	// UV.y follows river distance, so ripples flow around bends rather than
	// sliding diagonally across every reach in world space.
	vec2 flow = vec2(UV.x * 2.0, UV.y - TIME * 0.12);
	vec3 a = texture(nrm, flow).rgb * 2.0 - 1.0;
	vec3 b = texture(nrm, flow * vec2(2.1, 1.6) + vec2(0.31, -TIME * 0.035)).rgb * 2.0 - 1.0;
	NORMAL_MAP = normalize(a + b) * 0.5 + 0.5;
	float edge = min(UV.x, 1.0 - UV.x) * 2.0;
	float depth = smoothstep(0.0, 0.75, edge);
	float flecks = texture(flow_noise, flow * vec2(3.0, 2.0)).r;
	float foam = (1.0 - smoothstep(0.025, 0.18, edge)) * smoothstep(0.52, 0.7, flecks);
	vec3 shallow = vec3(0.16, 0.25, 0.17);
	vec3 deep = vec3(0.015, 0.09, 0.1);
	ALBEDO = mix(mix(shallow, deep, depth), vec3(0.63, 0.67, 0.58), foam * 0.6);
	ROUGHNESS = mix(0.05, 0.3, foam);
	SPECULAR = 0.8;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(ALBEDO, vec3(0.55, 0.68, 0.78), fres * 0.35);   // sky sheen at grazing angles
	NORMAL_MAP_DEPTH = mix(0.12, 0.3, depth);
	ALPHA = smoothstep(0.0, 0.055, edge) * mix(0.38, 0.88, depth);
}
"""


static func water_material() -> ShaderMaterial:
	var sh := M.shader(WATER_SHADER)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("nrm", M.normal_tex(0.08, 3, 4.0))
	m.set_shader_parameter("flow_noise", _noise(0.045, 91))
	return m


# ------------------------------------------------------------------ sky

const SKY_SHADER := """
shader_type sky;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 top_color : source_color = vec3(0.2, 0.35, 0.6);
uniform vec3 horizon_color : source_color = vec3(0.6, 0.65, 0.7);
uniform vec3 ground_color : source_color = vec3(0.1, 0.12, 0.1);
uniform vec3 sun_color : source_color = vec3(1.0, 0.9, 0.7);
uniform float night = 0.0;
uniform float sun_vis = 1.0;
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
float h3(vec3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 col = mix(horizon_color, top_color, smoothstep(-0.02, 0.45, h));
	col = mix(col, ground_color, smoothstep(0.0, -0.12, h));
	float sd = max(dot(d, sun_dir), 0.0);
	col += sun_color * (smoothstep(0.9992, 0.9996, sd) * 12.0 + pow(sd, 10.0) * 0.45 + pow(sd, 3.0) * 0.12) * sun_vis;
	// Two inexpensive noise layers form soft, drifting cloud banks.
	// haze: the sky whitens toward the horizon and around the sun
	col = mix(col, horizon_color * 1.04, pow(1.0 - clamp(h, 0.0, 1.0), 7.0) * 0.55);
	// Cloud deck on a curved dome (no streaking at the horizon): broad banks,
	// billow detail and wispy edges, lit from the sun side and shaded beneath.
	vec2 cloud_uv = d.xz / (h + 0.42) * 0.16 + vec2(TIME * 0.0005, TIME * 0.0002);
	float broad = texture(cloud_noise, cloud_uv).r;
	float detail = texture(cloud_noise, cloud_uv * 2.9 + 0.31).r;
	float wisp = texture(cloud_noise, cloud_uv * 7.3 + 0.67).r;
	float dens = broad * 0.62 + detail * 0.27 + wisp * 0.11;
	float cloud = smoothstep(0.5, 0.68, dens);
	cloud *= smoothstep(0.0, 0.14, h) * (1.0 - night * 0.8);
	float thick = smoothstep(0.52, 0.8, dens);
	float lit = 0.5 + 0.5 * texture(cloud_noise, cloud_uv + sun_dir.xz * 0.012).r - dens * 0.5 + 0.25;
	vec3 cloud_color = mix(vec3(0.97, 0.96, 0.94), mix(horizon_color, vec3(0.5, 0.52, 0.56), 0.55), thick * 0.75);
	cloud_color *= mix(0.86, 1.08, clamp(lit, 0.0, 1.0));
	cloud_color = mix(cloud_color, cloud_color * sun_color * 1.05, 0.35 * sun_vis);
	cloud_color = mix(cloud_color, horizon_color * 0.7, night);
	col = mix(col, cloud_color, cloud * 0.9);
	if (h > 0.0 && night > 0.01) {
		vec3 g = floor(d * 260.0);
		float s = h3(g);
		float star = step(0.9972, s) * smoothstep(0.02, 0.3, h);
		col += vec3(0.9, 0.95, 1.0) * star * night * (0.7 + 0.5 * sin(TIME * 2.0 + s * 90.0)) * 1.6;
		float md = dot(d, moon_dir);
		col += vec3(0.9, 0.93, 1.0) * smoothstep(0.99935, 0.9996, md) * night * 3.5;
		col += vec3(0.25, 0.32, 0.5) * pow(max(md, 0.0), 40.0) * night * 0.35;
	}
	COLOR = col;
}
"""


static func sky_material() -> ShaderMaterial:
	var sh := M.shader(SKY_SHADER)
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("cloud_noise", _noise(0.018, 83, 512))
	return m


# ------------------------------------------------------------------ town materials

## Running-bond brick: per-brick tone, recessed mortar, over-fired dark bricks,
## rain streaks and a band of dirt rising from the ground.
const BRICK_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.5, 0.26, 0.18);
uniform vec3 mortar_color : source_color = vec3(0.6, 0.58, 0.54);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float grime_h = 0.9;
%s
void fragment() {
	vec2 uv = face_uv();
	bool wall = abs(wn.y) <= 0.6;
	float n = texture(noise, uv * 0.11).r;
	float fine = texture(noise, uv * 2.2).r;
	vec3 col;
	float rough = 0.9;
	if (wall) {
		float course = 0.068;
		float blen = 0.215;
		float row = floor(uv.y / course);
		float u = uv.x + mod(row, 2.0) * blen * 0.5;
		float bi = floor(u / blen);
		vec2 f = vec2(fract(u / blen), fract(uv.y / course));
		float h = hash1(bi * 3.1 + row * 7.7);
		vec3 brick = base_color * (0.72 + 0.5 * h) * (0.85 + 0.3 * fine);
		brick = mix(brick, brick * vec3(0.6, 0.62, 0.7), smoothstep(0.78, 0.95, h) * 0.6);
		float mx = min(f.x, 1.0 - f.x) * blen;
		float my = min(f.y, 1.0 - f.y) * course;
		float mortar = 1.0 - smoothstep(0.004, 0.011, min(mx, my));
		col = mix(brick, mortar_color * (0.8 + 0.3 * fine), mortar);
		rough = mix(0.88, 0.97, mortar);
		float streak = texture(noise, vec2(uv.x * 1.3, uv.y * 0.05)).r;
		col *= 1.0 - smoothstep(0.55, 0.85, streak) * 0.22;
		col *= mix(0.55, 1.0, smoothstep(0.0, grime_h, wp.y + (n - 0.5) * 0.5));
	} else {
		col = mortar_color * 0.8 * (0.8 + 0.3 * n);
	}
	col *= 0.86 + 0.28 * n;
	ALBEDO = col * micro_detail(uv);
	ROUGHNESS = micro_rough(uv, rough);
	SPECULAR = 0.25;
	if (pbr_on > 0.5) {
		vec3 t; vec3 b;
		face_frame(VIEW_MATRIX, t, b);
		TANGENT = t; BINORMAL = b;
		NORMAL_MAP = texture(pbr_n, uv / pbr_tile).rgb;
		NORMAL_MAP_DEPTH = 1.3;
	}
}
"""

## Horizontal clapboard siding: overlapping boards with a shadow under each,
## peeling paint showing grey wood, mud splashed along the base.
const SIDING_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.58, 0.6, 0.52);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float board = 0.21;
%s
void fragment() {
	vec2 uv = face_uv();
	bool wall = abs(wn.y) <= 0.6;
	float n = texture(noise, uv * 0.13).r;
	float fine = texture(noise, vec2(uv.x * 0.6, uv.y * 3.0)).r;
	vec3 col = base_color;
	float rough = 0.9;
	if (wall) {
		float row = floor(uv.y / board);
		float f = fract(uv.y / board);
		float h = hash1(row * 5.3 + floor(uv.x / 3.7) * 1.7);
		col *= 0.82 + 0.3 * h;
		col *= mix(0.45, 1.0, smoothstep(0.0, 0.14, f));
		col *= mix(1.0, 1.12, smoothstep(0.86, 1.0, f));
		float peel = texture(noise, vec2(uv.x * 0.22, uv.y * 0.8) + h).r;   // long flakes along each board
		float bare = smoothstep(0.66, 0.7, peel + (1.0 - smoothstep(0.0, 1.5, wp.y)) * 0.12);
		col = mix(col, vec3(0.3, 0.27, 0.23) * (0.7 + 0.5 * fine), bare);
		col *= mix(0.62, 1.0, smoothstep(0.0, 0.7, wp.y + (n - 0.5) * 0.4));
		rough = mix(0.72, 0.95, bare);
	} else {
		col *= 0.75 + 0.3 * n;
	}
	col *= 0.9 + 0.2 * fine;
	vec2 muv = vec2(uv.x, uv.y * 1.0 + floor(uv.y / board) * 0.37);
	ALBEDO = col * mix(1.0, micro_detail(muv), 0.7);
	ROUGHNESS = micro_rough(muv, rough);
	SPECULAR = 0.3;
	if (pbr_on > 0.5) {
		vec3 t; vec3 b;
		face_frame(VIEW_MATRIX, t, b);
		TANGENT = t; BINORMAL = b;
		NORMAL_MAP = texture(pbr_n, muv / pbr_tile).rgb;
		NORMAL_MAP_DEPTH = 0.8;
	}
}
"""

## Rendered plaster / stucco: blotchy repairs, hairline cracks, rain streaks, dirty base.
const PLASTER_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.47, 0.45, 0.41);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
%s
void fragment() {
	vec2 uv = face_uv();
	bool wall = abs(wn.y) <= 0.6;
	float n = texture(noise, uv * 0.09).r;
	float mid = texture(noise, uv * 0.35 + 0.2).r;
	float fine = texture(noise, uv * 3.1).r;
	vec3 col = base_color * (0.8 + 0.3 * n) * (0.88 + 0.24 * fine);
	col = mix(col, col * vec3(0.92, 0.9, 0.86), smoothstep(0.55, 0.75, mid) * 0.5);
	float crack = 1.0 - smoothstep(0.0, 0.012, abs(texture(noise, uv * 0.21 + 0.6).r - 0.5));
	crack *= smoothstep(0.5, 0.7, n);
	col *= 1.0 - crack * 0.55;
	if (wall) {
		float streak = texture(noise, vec2(uv.x * 1.1, uv.y * 0.06)).r;
		col *= 1.0 - smoothstep(0.55, 0.85, streak) * 0.2;
		col *= mix(0.6, 1.0, smoothstep(0.0, 1.0, wp.y + (n - 0.5) * 0.5));
	}
	ALBEDO = col * micro_detail(uv);
	ROUGHNESS = micro_rough(uv, 0.92);
	SPECULAR = 0.2;
	if (pbr_on > 0.5) {
		vec3 t; vec3 b;
		face_frame(VIEW_MATRIX, t, b);
		TANGENT = t; BINORMAL = b;
		NORMAL_MAP = texture(pbr_n, uv / pbr_tile).rgb;
		NORMAL_MAP_DEPTH = 1.0;
	}
}
"""

## Asphalt: speckled aggregate, faded old patches, tar-sealed cracks and
## darker, smoother tyre tracks `lane` metres either side of the road axis.
const ASPHALT_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.1, 0.1, 0.105);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float lane = 2.5;
%s
void fragment() {
	vec2 p = wp.xz;
	float macro = texture(noise, p * 0.012).r;
	float n = texture(noise, p * 0.08).r;
	float grain = texture(noise, p * 2.4).r;
	float grain2 = texture(noise, p * 5.1 + 0.3).r;
	vec3 col = base_color * (0.8 + 0.5 * macro) * (0.82 + 0.4 * n);
	col *= 0.75 + 0.8 * grain * grain2;
	col = mix(col, vec3(0.3, 0.3, 0.29), step(0.86, grain2) * 0.35);
	float old = smoothstep(0.55, 0.8, texture(noise, p * 0.02 + 0.7).r);
	col = mix(col, col * vec3(1.6, 1.58, 1.5), old * 0.6);
	float cf = texture(noise, p * 0.09 + 0.25).r;
	float crack = 1.0 - smoothstep(0.0, 0.01, abs(cf - 0.5));
	crack *= smoothstep(0.45, 0.6, texture(noise, p * 0.03 + 0.9).r);
	col *= 1.0 - crack * 0.6;
	float wear = 0.0;
	if (lane > 0.0) {
		float wx = min(abs(abs(p.x) - (lane - 0.8)), abs(abs(p.x) - (lane + 0.8)));
		float wz = min(abs(abs(p.y) - (lane - 0.8)), abs(abs(p.y) - (lane + 0.8)));
		wear = (1.0 - smoothstep(0.12, 0.5, min(wx, wz))) * (0.6 + 0.4 * macro);
	}
	col *= 1.0 - wear * 0.35;
	ALBEDO = col * micro_detail(p);
	ROUGHNESS = micro_rough(p, mix(0.9, 0.7, wear) - crack * 0.1);
	SPECULAR = 0.3;
	vec3 nA = texture(nrm, p * 0.8).rgb * 2.0 - 1.0;
	vec3 nB = texture(pbr_n, p / pbr_tile).rgb * 2.0 - 1.0;
	NORMAL_MAP = normalize(mix(nA, vec3(nA.xy * 0.4 + nB.xy * 1.6, nA.z), pbr_on)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.5, 1.0, pbr_on);
}
"""

## Concrete sidewalk slabs with bevelled joints, a few cracked slabs and stains.
const SIDEWALK_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.44, 0.44, 0.42);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float slab = 1.5;
%s
void fragment() {
	vec2 p = wp.xz;
	vec2 cell = floor(p / slab);
	vec2 f = fract(p / slab);
	float h = hash1(cell.x * 13.1 + cell.y * 7.3);
	float n = texture(noise, p * 0.07).r;
	float fine = texture(noise, p * 2.0).r;
	vec3 col = base_color * (0.86 + 0.22 * h) * (0.86 + 0.26 * n) * (0.9 + 0.2 * fine);
	float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)) * slab;
	col *= mix(0.5, 1.0, smoothstep(0.0, 0.025, edge));
	col *= mix(1.0, 1.08, 1.0 - smoothstep(0.025, 0.06, edge));
	float crack = 1.0 - smoothstep(0.0, 0.01, abs(texture(noise, p * 0.17 + 0.4).r - 0.5));
	crack *= step(0.72, h);
	col *= 1.0 - crack * 0.5;
	float stain = smoothstep(0.6, 0.85, texture(noise, p * 0.05 + 0.33).r);
	col *= 1.0 - stain * 0.25;
	vec2 mp = p + cell * 0.61;   // every slab was cast separately
	ALBEDO = col * micro_detail(mp);
	ROUGHNESS = micro_rough(mp, 0.9);
	SPECULAR = 0.25;
	vec3 nA = texture(nrm, p * 0.6).rgb * 2.0 - 1.0;
	vec3 nB = texture(pbr_n, mp / pbr_tile).rgb * 2.0 - 1.0;
	NORMAL_MAP = normalize(mix(nA, vec3(nA.xy * 0.4 + nB.xy * 1.4, nA.z), pbr_on)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(0.25, 0.9, pbr_on);
}
"""

## Distant city blocks beyond the wall: dark facades with a grid of windows
## that light up (randomly, per window) as night falls.
const SKYLINE_SHADER := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base_color : source_color = vec3(0.1, 0.105, 0.115);
uniform vec3 window_color : source_color = vec3(1.0, 0.8, 0.5);
uniform sampler2D noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float night = 0.0;
%s
void fragment() {
	vec2 uv = face_uv();
	bool wall = abs(wn.y) <= 0.6;
	float n = texture(noise, uv * 0.05).r;
	vec3 col = base_color * (0.8 + 0.4 * n);
	vec3 emit = vec3(0.0);
	if (wall) {
		vec2 g = vec2(uv.x / 2.6, (uv.y - 1.2) / 3.1);
		vec2 cell = floor(g);
		vec2 f = fract(g);
		float win = step(0.25, f.x) * step(f.x, 0.8) * step(0.2, f.y) * step(f.y, 0.7) * step(1.2, uv.y);
		float h = hash1(cell.x * 17.3 + cell.y * 5.9 + floor(wp.x * 0.07) * 3.3 + floor(wp.z * 0.07) * 2.1);
		float lit = step(0.88 - night * 0.45, h) * win;
		// concrete frame: a floor slab line under every storey, a pier between bays,
		// weather streaks running down from the sills
		float slab = 1.0 - smoothstep(0.0, 0.07, f.y) * smoothstep(0.0, 0.05, 1.0 - f.y);
		float pier = 1.0 - smoothstep(0.0, 0.04, f.x) * smoothstep(0.0, 0.04, 1.0 - f.x);
		col *= 1.0 + 0.22 * max(slab, pier * 0.6) * step(1.2, uv.y);
		float streak = texture(noise, vec2(uv.x * 0.9, uv.y * 0.04)).r;
		col *= 1.0 - smoothstep(0.5, 0.8, streak) * 0.28;
		// curtains / blinds: some panes are pale, most are dark glass mirroring the sky
		float blind = step(0.62, hash1(h * 91.0)) * 0.5;
		col = mix(col, mix(vec3(0.03, 0.04, 0.055), vec3(0.3, 0.29, 0.26), blind), win);
		emit = window_color * lit * (0.03 + 1.5 * night) * (0.6 + 0.4 * hash1(h * 50.0));
		col *= mix(0.6, 1.0, smoothstep(0.0, 6.0, wp.y));
		ROUGHNESS = mix(0.85, 0.08, win * (1.0 - blind * 2.0));
		SPECULAR = mix(0.2, 0.7, win);
	} else {
		ROUGHNESS = 0.9;
		SPECULAR = 0.2;
	}
	ALBEDO = col;
	EMISSION = emit;
}
"""


static func brick_material(color: Color, mortar: Color = Color(0.6, 0.58, 0.54)) -> ShaderMaterial:
	var m := _face_material(BRICK_SHADER, color, 71)
	m.set_shader_parameter("mortar_color", mortar)
	_micro(m, "concrete", 0.9)    # fired-clay grain and gritty mortar
	return m


static func siding_material(color: Color) -> ShaderMaterial:
	var m := _face_material(SIDING_SHADER, color, 79)
	m.set_meta("surface", "wood")
	_micro(m, "planks", 1.6)
	return m


static func plaster_material(color: Color) -> ShaderMaterial:
	var m := _face_material(PLASTER_SHADER, color, 83)
	_micro(m, "concrete", 1.3)
	return m


static func skyline_material() -> ShaderMaterial:
	return _face_material(SKYLINE_SHADER, Color(0.27, 0.265, 0.26), 89)


## lane: distance of the tyre tracks from the road axis (0 = none, e.g. parking lots).
static func asphalt_material(lane: float = 2.5) -> ShaderMaterial:
	var m := _face_material(ASPHALT_SHADER, Color(0.1, 0.1, 0.105), 97)
	m.set_shader_parameter("nrm", M.normal_tex(0.2, 23, 4.0, true))
	m.set_shader_parameter("lane", lane)
	_micro(m, "asphalt", 2.2)
	return m


static func sidewalk_material(color: Color = Color(0.44, 0.44, 0.42)) -> ShaderMaterial:
	var m := _face_material(SIDEWALK_SHADER, color, 101)
	m.set_shader_parameter("nrm", M.normal_tex(0.1, 29, 3.0))
	_micro(m, "concrete", 1.4)
	return m
