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

    if draws.quads.count == 0 {
        return {}, .[];
    }
    engine_check(draws.quad_batches.count > 0);

    for 0..draws.quad_batches.count-1 {
        batch := *draws.quad_batches[it];
        if it != draws.quad_batches.count-1 {
            next := *draws.quad_batches[it+1];
            batch.vertex_count = xx max(next.first_vertex - batch.first_vertex, 0);
        } else {
            batch.vertex_count = xx max(draws.quads.count - batch.first_vertex, 0);
        }
    }

    size := draws.quads.count * size_of(Quad_Vertex);
    buffer := create_gpu_buffer(frame.temp_allocator, .HOST_VISIBLE_BUFFER, size, .STORAGE_BUFFER_BIT);

    vertices := cast(*Quad_Vertex) gpu_mapped(buffer);
    memcpy(vertices, draws.quads.data, size);

    return buffer, draws.quad_batches;
}
