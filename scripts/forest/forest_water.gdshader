// forest_water.gdshader — moving water for the forest creeks + Reed pond (12-02).
// On a Line2D (texture tiled along it): UV.x runs down the creek in widths, UV.y across.
// On the pond's Polygon2D (pond = 1): UV is 0..1 over the pond's box, the water drifts.
// Deep middle, see-through shallow edges (the baked bank / silt shows), streaks of
// foam carried downstream, sparkle, a foam lip at the banks; frozen → cracked ice,
// flood → fast brown water.
shader_type canvas_item;

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec4 deep_col : source_color = vec4(0.12, 0.32, 0.5, 1.0);
uniform vec4 shallow_col : source_color = vec4(0.3, 0.55, 0.62, 1.0);
uniform vec4 foam_col : source_color = vec4(0.9, 0.95, 0.97, 1.0);
uniform float width_px = 110.0;     // the line's width (or the pond's size) in px
uniform float flow = 40.0;          // px per second downstream
uniform float foam = 0.3;           // streak amount (brooks + floods more)
uniform float frozen = 0.0;
uniform float pond = 0.0;
uniform vec2 pond_size = vec2(680.0, 440.0);

void fragment() {
	float across;
	vec2 p;                                  // px, in the water's own frame
	vec2 drift;
	if (pond > 0.5) {
		vec2 c = (UV - 0.5) * 2.0;
		across = clamp(length(c), 0.0, 1.0);
		p = UV * pond_size;
		drift = vec2(sin(TIME * 0.11), cos(TIME * 0.09)) * 30.0;
	} else {
		across = abs(UV.y * 2.0 - 1.0);
		p = vec2(UV.x * width_px, UV.y * width_px);
		drift = vec2(-TIME * flow, 0.0);
	}
	float depth = 1.0 - smoothstep(0.35, 1.0, across);
	float n1 = texture(noise_tex, (p + drift) / vec2(420.0, 85.0)).r;
	float n2 = texture(noise_tex, (p + drift * 1.6) / vec2(200.0, 45.0) + vec2(0.37, 0.11)).r;
	float n3 = texture(noise_tex, (p + drift * 2.2) / vec2(48.0, 30.0) + vec2(0.71, 0.53)).r;
	vec3 col = mix(shallow_col.rgb, deep_col.rgb, depth);
	col *= 0.92 + (n1 - 0.5) * 0.25;
	if (frozen > 0.5) {
		float crack = 1.0 - smoothstep(0.0, 0.025, abs(n2 - 0.5));
		vec3 ice = mix(vec3(0.72, 0.82, 0.88), vec3(0.86, 0.92, 0.96), n1);
		ice = mix(ice, vec3(0.97, 0.99, 1.0), crack * 0.8);
		COLOR = vec4(ice, 0.97);
	} else {
		// foam streaks drawn downstream
		float streak = smoothstep(0.6, 0.72, n1 * 0.55 + n2 * 0.45);
		col = mix(col, foam_col.rgb, streak * foam * (0.4 + 0.6 * depth));
		// a broken foam lip along the banks
		float lip = smoothstep(pond > 0.5 ? 0.93 : 0.8, 0.99, across) * smoothstep(0.35, 0.7, n3) * (pond > 0.5 ? 0.6 : 1.0);
		col = mix(col, foam_col.rgb, lip * 0.55);
		// sun glints
		float glint = smoothstep(0.86, 0.95, n3) * smoothstep(0.55, 0.8, n2);
		col += glint * 0.35;
		COLOR = vec4(col, mix(pond > 0.5 ? 0.88 : 0.55, 0.96, depth));
	}
}
