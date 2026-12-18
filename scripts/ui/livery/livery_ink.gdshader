// livery_ink.gdshader — shades the vinyl/text layer of the livery editor with
// the Blender-rendered "printed ink" layer, so artwork wraps and darkens around
// the can/bottle exactly like the body under it. The ink is drawn into a
// transparent SubViewport (premultiplied colour), shown full-canvas here.
shader_type canvas_item;
render_mode blend_premul_alpha;

uniform sampler2D shade_tex : filter_linear;
uniform vec4 img_rect = vec4(0.0, 0.0, 1.0, 1.0);   // container image rect, canvas px (x, y, w, h)
uniform vec2 canvas_size = vec2(1.0, 1.0);
uniform float gain = 1.0;

void fragment() {
	vec4 ink = texture(TEXTURE, UV);
	vec2 suv = (UV * canvas_size - img_rect.xy) / img_rect.zw;
	vec4 s = texture(shade_tex, clamp(suv, vec2(0.0), vec2(1.0)));
	float inside = step(0.0, suv.x) * step(suv.x, 1.0) * step(0.0, suv.y) * step(suv.y, 1.0) * s.a;
	vec3 sh = mix(vec3(1.0), min(s.rgb * gain, vec3(1.15)), inside);
	// Vinyls only exist ON the container (can body / paper label) — clip to it.
	float clip = inside;
	COLOR = vec4(ink.rgb * sh, ink.a) * clip;
}
