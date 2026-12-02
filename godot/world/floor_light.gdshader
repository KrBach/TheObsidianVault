// The floor's light on the graphics card (Kristian's lag report, 2 Dec 2026). The floor is drawn once
// per level (world_view.gd FloorChunk) and this lights it every frame (light_common.gdshaderinc). A
// sprite is multiplied by the light, brighter and capped, in 1/16 steps (Lighting.sprite_factor).
shader_type canvas_item;

#include "res://world/light_common.gdshaderinc"

varying flat vec3 lit;
varying flat float bright;

void vertex() {
	// The vertex colour carries the cell (g, b: x and y over 256) and its small brightness difference
	// (r), so a tile takes one light edge to edge, wherever it lies in the floor atlas. The light is
	// worked out once a corner, not once a pixel.
	lit = cell_light(round(COLOR.gb * 256.0));
	bright = COLOR.r;
}

void fragment() {
	vec3 f = round(clamp(lit * bright * 1.6, 0.0, 1.15) * 16.0) / 16.0;
	vec4 tex = texture(TEXTURE, UV);
	COLOR = vec4(tex.rgb * f, tex.a);
}
