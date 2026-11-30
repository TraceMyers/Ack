layout(location=0) out vec4  out_color;
layout(location=1) out vec2  out_uv1;
layout(location=2) out vec2  out_uv2;
layout(location=3) out vec2  out_uv3;
layout(location=4) out float out_rounding;
layout(location=5) out flat int out_index1;
layout(location=6) out flat int out_index2;
layout(location=7) out flat int out_index3;

void main() {
    Quad_Vertex vertex = pc.quad_vertices.v[gl_VertexIndex];
    gl_Position    = vec4(vertex.position, 0.0, 1.0);
    out_color      = vertex.color;
    out_uv1        = vertex.uv1;
    out_uv2        = vertex.uv2;
    out_uv3        = vertex.uv3;
    out_rounding   = vertex.rounding;
    out_index1     = vertex.index1;
    out_index2     = vertex.index2;
    out_index3     = vertex.index3;
}
