// Prints a design on the canvas part of a FEST prop (its "_tint" picture: white cloth
// with the folds and shading). Outside `area` the cloth just takes the base colour.
shader_type canvas_item;
uniform sampler2D art : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 area = vec4(0.0, 0.0, 1.0, 1.0);     // x, y, w, h in the picture (0–1)
uniform vec4 base : source_color = vec4(1.0);
void fragment() {
	vec4 cloth = texture(TEXTURE, UV);
	vec2 p = (UV - area.xy) / area.zw;
	vec3 ink = base.rgb;
	if (p.x >= 0.0 && p.x <= 1.0 && p.y >= 0.0 && p.y <= 1.0) {
		vec4 a = texture(art, p);
		ink = mix(ink, a.rgb, a.a);
	}
	COLOR = vec4(cloth.rgb * ink, cloth.a);
}
