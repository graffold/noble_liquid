shader_type canvas_item;
// Photo "camera" grade for a social post (PostPhotoView): the whole shot (scene +
// beer + can) goes through it like light through a lens — brightness from the time
// of day × exposure, colour temperature, a little contrast / saturation, vignette.

uniform float brightness = 1.0;   // 1 = correct exposure
uniform float warmth = 0.0;       // -1 blue … +1 orange
uniform float contrast = 1.0;
uniform float saturation = 1.0;
uniform float vignette = 0.25;

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec3 col = c.rgb * brightness;
	// highlight roll-off so over-exposure clips softly toward white
	col = col / (1.0 + max(col - vec3(1.0), vec3(0.0)));
	col.r *= 1.0 + 0.16 * warmth;
	col.g *= 1.0 + 0.04 * warmth;
	col.b *= 1.0 - 0.20 * warmth;
	col = (col - 0.5) * contrast + 0.5;
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(l), col, saturation);
	vec2 d = UV - vec2(0.5);
	col *= 1.0 - vignette * smoothstep(0.25, 0.75, length(d) * 1.2);
	COLOR = vec4(clamp(col, 0.0, 1.0), c.a);
}
