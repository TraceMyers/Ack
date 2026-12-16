Quad_Vertex :: struct {
    position: Vector2;
    uv1: Vector2;
    uv2: Vector2;
    uv3: Vector2;
    color: Color4f;
    rounding: float32;
    index1: s32;
    index2: s32;
    index3: s32;
}

prepare_quad_draws :: (frame: *GPU_Frame) -> vertices: GPU_Buffer, batches: []Quad_Batch {
    using engine.renderer;

    if draws.quad_batches.count == 0 {
        return {}, .[];
    }

    // a batch ends where the next batch drawing from the same vertices begins. FONT batches draw
    // glyph instances, the rest draw quad vertices.
    next_quad_vertex  := draws.quads.count;
    next_glyph_vertex := draws.glyphs.count * 6;
    for < *batch : draws.quad_batches {
        if batch.mode == .FONT {
            batch.vertex_count = xx (next_glyph_vertex - batch.first_vertex);
            next_glyph_vertex  = batch.first_vertex;
        } else {
            batch.vertex_count = xx (next_quad_vertex - batch.first_vertex);
            next_quad_vertex   = batch.first_vertex;
        }
    }

    if draws.quads.count == 0 {
        return {}, draws.quad_batches;
    }

    size := draws.quads.count * size_of(Quad_Vertex);
    buffer := create_gpu_buffer(frame.temp_allocator, .HOST_VISIBLE_BUFFER, size, .STORAGE_BUFFER_BIT);

    vertices := cast(*Quad_Vertex) gpu_mapped(buffer);
    memcpy(vertices, draws.quads.data, size);

    return buffer, draws.quad_batches;
}
