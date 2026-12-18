// Soft brown ink outline for the gouache look (inverted hull, used as next_pass).
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque;

uniform vec4 ink : source_color = vec4(0.18, 0.11, 0.08, 1.0);
uniform float width = 0.006;

void vertex() {
	VERTEX += NORMAL * width;
}

void fragment() {
	ALBEDO = ink.rgb;
}
