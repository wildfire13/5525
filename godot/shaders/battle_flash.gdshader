shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D portrait : source_color, filter_linear_mipmap;

void vertex() {
	// Match Sprite3D billboarding without replacing its down or dissolve material.
	mat4 facing = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	facing[0].xyz *= length(MODEL_MATRIX[0].xyz);
	facing[1].xyz *= length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * facing;
	MODELVIEW_MATRIX[3].z += 0.012;
}

void fragment() {
	vec4 texel = texture(portrait, UV);
	if (texel.a < 0.15) { discard; }
	ALBEDO = mix(texel.rgb, vec3(1.0), 0.72);
}
