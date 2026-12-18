shader_type canvas_item;

// Chroma-keys the reference-sheet background to transparent at render time,
// so we don't have to physically edit the PNG. Tune key_color / threshold in
// the AnimatedSprite2D's material once the real sheet is in.
//
//   key_color : the background colour to remove (the sheet's neutral grey)
//   threshold : how close a pixel must be to key_color to start fading out
//   softness  : width of the fade band (anti-aliases the cut edge)

uniform vec4  key_color : source_color = vec4(0.70, 0.70, 0.70, 1.0);
uniform float threshold : hint_range(0.0, 1.0) = 0.18;
uniform float softness  : hint_range(0.0, 0.5) = 0.06;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float dist = distance(tex.rgb, key_color.rgb);
	// dist < threshold  -> fully transparent (it's background)
	// dist > threshold+softness -> fully opaque (it's the character)
	float a = smoothstep(threshold, threshold + softness, dist);
	COLOR = vec4(tex.rgb, tex.a * a);
}
