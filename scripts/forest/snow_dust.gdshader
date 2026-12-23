// snow_dust.gdshader — snow lying on trees, rocks, bridges and trails in the forest
// (ForestSeason). Whatever catches the light catches the snow, so the shading of the
// baked sprites still reads underneath.
shader_type canvas_item;

uniform float amount : hint_range(0.0, 1.0) = 0.6;
uniform float cover : hint_range(0.0, 1.0) = 0.0;   // least share of the snow even dark parts get

void fragment() {
	float l = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
	vec3 white = mix(vec3(0.70, 0.78, 0.88), vec3(0.96, 0.98, 1.0), smoothstep(0.1, 0.5, l));
	COLOR.rgb = mix(COLOR.rgb, white, amount * max(cover, smoothstep(0.06, 0.42, l)));
}
