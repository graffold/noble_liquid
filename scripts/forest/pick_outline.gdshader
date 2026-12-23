// pick_outline.gdshader — a gold edge round a plant you can pick right now
// (PlantReadability). It follows the plant's own shape; the soft ground shadow and
// the little gaps between leaves don't count.
shader_type canvas_item;

uniform float strength : hint_range(0.0, 1.0) = 0.0;   // 0 = no edge
uniform float width = 3.2;                             // texels
uniform vec4 edge : source_color = vec4(1.0, 0.80, 0.26, 1.0);

const float SOLID = 0.62;

float solid(vec4 c) {
	return step(SOLID, c.a) * step(0.03, max(c.r, max(c.g, c.b)));   // (a deep shadow is pure black)
}

void fragment() {
	vec4 px = texture(TEXTURE, UV);
	if (max(px.r, max(px.g, px.b)) < 0.03) {      // ground shadow: drop its faint square haze
		COLOR.a *= smoothstep(0.10, 0.40, px.a);
	}
	if (strength > 0.0 && solid(px) < 0.5) {
		float near = 0.0;
		float around = 0.0;
		for (int i = 0; i < 12; i++) {
			float a = float(i) * 0.5235988;
			vec2 d = vec2(cos(a), sin(a)) * TEXTURE_PIXEL_SIZE;
			near = max(near, max(solid(texture(TEXTURE, UV + d * width)), solid(texture(TEXTURE, UV + d * width * 0.5))));
			around += solid(texture(TEXTURE, UV + d * width * 3.5));
		}
		COLOR = mix(COLOR, edge, near * step(around, 6.5) * strength);
	}
}
