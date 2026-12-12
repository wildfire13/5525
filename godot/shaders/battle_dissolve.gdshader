// Adapted from GDQuest's Dissolve3D. See GDQuest-MIT.txt.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;

uniform sampler2D pattern : source_color, filter_linear_mipmap, hint_default_white;
uniform vec4 pigment : source_color = vec4(1.0);
uniform sampler2D dissolve_texture : repeat_enable, filter_linear;
uniform float dissolve_amount : hint_range(0.0, 1.0);
uniform bool portrait = false;
varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 base = texture(pattern, UV) * pigment;
	// Project one field across the model, including untextured surfaces.
	vec2 coord = portrait ? UV : world_position.xz + world_position.y * vec2(0.43, 0.8);
	float noise = smoothstep(0.14, 0.86, texture(dissolve_texture, coord).r);
	float edge = mix(-0.15, 1.09, dissolve_amount);
	float remaining = smoothstep(edge - 0.08, edge, noise);
	float ember = 1.0 - smoothstep(edge, edge + 0.14, noise);
	if (base.a * remaining < 0.05) { discard; }
	ALBEDO = mix(base.rgb, vec3(1.0, 0.39, 0.07), ember);
	EMISSION = vec3(1.0, 0.82, 0.37) * ember * ember * 1.35;
	ALPHA = base.a * remaining;
}
