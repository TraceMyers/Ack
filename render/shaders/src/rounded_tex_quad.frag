layout(location=0) in vec4  in_tint;
layout(location=1) in vec2  in_uv1;
layout(location=2) in vec2  in_uv2;
layout(location=3) in vec2  in_uv3;
layout(location=4) in float in_rounding;
layout(location=5) in flat int in_index1;
layout(location=6) in flat int in_index2;
layout(location=7) in flat int in_index3;

layout(location=0) out vec4 out_color;

void main() {
    vec2 pos  = in_uv1; // pixels from the rect's upper left
    vec2 size = in_uv2; // rect size in pixels

    float radius = min(in_rounding, 0.5 * min(size.x, size.y));

    // how far past the nearest corner circle's center, per axis
    vec2 past_center = max(radius - pos, pos - (size - radius));

    float dist_inside; // distance inside the outline, negative when outside
    if (past_center.x > 0.0 && past_center.y > 0.0) {
        dist_inside = radius - length(past_center); // in a corner
    } else {
        vec2 dist_to_side = min(pos, size - pos);
        dist_inside = min(dist_to_side.x, dist_to_side.y);
    }

    out_color = texture(textures[nonuniformEXT(in_index1)], in_uv3) * in_tint;
    out_color.a *= clamp(dist_inside + 0.5, 0.0, 1.0); // 1px fade centered on the outline
}
