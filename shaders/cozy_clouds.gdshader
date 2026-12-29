// The clouds of cozy_clouds.gd. They keep their distance from the camera, like a real sky, and drift slowly round it.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform sampler2D sheet : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 light : source_color = vec3(1.0);
uniform vec3 haze : source_color = vec3(0.82, 0.80, 0.74);

void vertex() {
	// UV2.x = how hazy; UV2.y = turns round the sky per hour. A whole number: TIME starts over every hour.
	float turn = TIME * UV2.y * TAU / 3600.0;
	float c = cos(turn);
	float s = sin(turn);
	vec3 at = vec3(c * VERTEX.x + s * VERTEX.z, VERTEX.y, c * VERTEX.z - s * VERTEX.x);
	// All four corners start at the middle of the cloud's flat bottom; CUSTOM0 is how far across and up each one goes. Spread
	// out across the screen like this, the cloud always sits level.
	VERTEX = mat3(VIEW_MATRIX) * at + vec3(CUSTOM0.xy, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec4 t = texture(sheet, UV);
	ALBEDO = mix(t.rgb * light * 1.08, haze, UV2.x);
	ALPHA = t.a * (1.0 - UV2.x * 0.5);
}
