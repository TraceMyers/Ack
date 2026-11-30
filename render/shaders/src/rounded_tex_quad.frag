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
    float corner_radius = in_rounding;
    vec2 local_pos = in_uv1;

    vec2 corner_diff = max(corner_radius - local_pos, local_pos - (in_uv2 - corner_radius));
    corner_diff = max(corner_diff, 0.0);

    float corner_dist_sq   = dot(corner_diff, corner_diff);
    float corner_radius_sq = corner_radius * corner_radius;

    Material mat = pc.materials.m[in_index1];
    out_color = texture(textures[nonuniformEXT(mat.albedo_tex)], in_uv3) * mat.albedo_factor * in_tint;

    if (corner_dist_sq > corner_radius_sq) {
        float corner_dist = sqrt(corner_dist_sq);
        float diff = max(corner_radius - (corner_dist - 1.5), 0.0);
        out_color.a *= diff * 0.6666;
    }
}
