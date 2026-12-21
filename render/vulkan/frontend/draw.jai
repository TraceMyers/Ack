// immediate draws: things drawn for one frame only. call these any time before the renderer 
// updates. they're cleared after each rendered frame (except timed lines, which last until their 
// time runs out).

Quad_Draw_Mode :: enum s32 {
    NONE;
    COLOR;
    TEXTURE;
    FONT;
}

// FONT batches draw glyphs, 6 vertices per glyph instance. the others draw from quads.
Quad_Batch :: struct {
    mode: Quad_Draw_Mode;
    first_vertex: s32;
    vertex_count: s32;
    // FONT batches only: the address of the font's gpu buffer. kept instead of the font, which can be
    // unloaded before the frame renders. its buffer can't be destroyed until the frame is done.
    glyph_font: VkDeviceAddress;
}

Frame_Draws :: struct {
    lines:           [..]Line_Draw;
    timed_lines:     [..]Timed_Line_Draw;
    quads:           [..]Quad_Vertex;
    glyphs:          [..]Glyph_Instance;
    quad_batches:    [..]Quad_Batch;
    buffered_glyphs: [..]Glyph_Instance;
    buffered_font:   *Font;
}

Line_Draw :: struct {
    a:     Vector3;
    b:     Vector3;
    color: Color4b;
    width: float;
    layer: Draw_Layer;
}

Timed_Line_Draw :: struct {
    draw: Line_Draw;
    time_remaining: float;
}

// draw_in_front puts a debug draw in LAYER_1, so it draws over everything
in_front_layer :: inline (draw_in_front: bool) -> Draw_Layer {
    return ifx draw_in_front then .LAYER_1 else .GAME;
}

// -----------------------------------------------------------------------------------
// -------------------------------------------------------------------------------- 2D

draw_quad_2d :: (upper_left: Vector2, lower_right: Vector2, color: Color4f, rounding_factor := 0.0, size_dependent_rounding := true) {
    using engine.renderer;

    set_quad_draw_mode(.COLOR);

    using draw_quad_2d_body(upper_left, lower_right, rounding_factor, size_dependent_rounding);

    array_add(*draws.quads, Quad_Vertex.{ndc_ul, uv_ul, uv_lr, {}, color, rounding, 0, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_lr, uv_lr, uv_lr, {}, color, rounding, 0, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_ll, uv_ll, uv_lr, {}, color, rounding, 0, 0, 0});

    array_add(*draws.quads, Quad_Vertex.{ndc_ul, uv_ul, uv_lr, {}, color, rounding, 0, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_ur, uv_ur, uv_lr, {}, color, rounding, 0, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_lr, uv_lr, uv_lr, {}, color, rounding, 0, 0, 0});
}

draw_quad_2d :: (upper_left: Vector2, lower_right: Vector2, texture: Texture, tint := COLOR4F_WHITE, rounding_factor := 0.0, size_dependent_rounding := true, uv_upper_left := Vector2.{0, 0}, uv_lower_right := Vector2.{1,1}) {
    using engine.renderer;

    set_quad_draw_mode(.TEXTURE);

    using draw_quad_2d_body(upper_left, lower_right, rounding_factor, size_dependent_rounding);

    slot := engine.renderer.texture_buffers[texture.buffer_index].image.texture_slot;

    tex_ul := uv_upper_left;
    tex_lr := uv_lower_right;
    tex_ur := Vector2.{tex_lr.x, tex_ul.y};
    tex_ll := Vector2.{tex_ul.x, tex_lr.y};

    array_add(*draws.quads, Quad_Vertex.{ndc_ul, uv_ul, uv_lr, tex_ul, tint, rounding, slot, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_lr, uv_lr, uv_lr, tex_lr, tint, rounding, slot, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_ll, uv_ll, uv_lr, tex_ll, tint, rounding, slot, 0, 0});

    array_add(*draws.quads, Quad_Vertex.{ndc_ul, uv_ul, uv_lr, tex_ul, tint, rounding, slot, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_ur, uv_ur, uv_lr, tex_ur, tint, rounding, slot, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_lr, uv_lr, uv_lr, tex_lr, tint, rounding, slot, 0, 0});
}

draw_quad_2d :: inline (a: Vector2, b: Vector2, c: Vector2, d: Vector2, color: Color4f) {
    using engine.renderer;
    draw_quad_2d(a, b, c, d, color, color, color, color);
}

draw_quad_2d :: (a: Vector2, b: Vector2, c: Vector2, d: Vector2, color_a: Color4f, color_b: Color4f, color_c: Color4f, color_d: Color4f, rounding_factor := 0.0, size_dependent_rounding := true) {
    using engine.renderer;

    set_quad_draw_mode(.COLOR);

    REFERENCE_CORNER_RADIUS :: 48.0; // todo: resolution dependent?
    REFERENCE_MIN_DIMENSION :: 1000.0;

    uv_ul := Vector2.{};
    uv_lr := d - a;
    uv_ur := b - a;
    uv_ll := c - a;
    min_dim := min(uv_lr.x, uv_lr.y);

    rounding: float = ---;

    if size_dependent_rounding {
        size_factor := min_dim * (1.0 / REFERENCE_MIN_DIMENSION);
        // haven't investigated why, but having rounding decrease by half the relative size delta
        // looks best to my eyes. 
        rounding = 0.5 * (1 + size_factor) * rounding_factor * REFERENCE_CORNER_RADIUS;
    } else {
        rounding = rounding_factor * REFERENCE_CORNER_RADIUS;
    }

    inv_viewport := Vector2.{1,1} / get_window_viewport();

    ndc_a := ndc(a, inv_viewport);
    ndc_b := ndc(b, inv_viewport);
    ndc_c := ndc(c, inv_viewport);
    ndc_d := ndc(d, inv_viewport);

    array_add(*draws.quads, Quad_Vertex.{ndc_a, uv_ul, uv_lr, {0,0}, color_a, rounding, 0, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_d, uv_lr, uv_lr, {1,1}, color_d, rounding, 0, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_c, uv_ll, uv_lr, {0,1}, color_c, rounding, 0, 0, 0});
                                                             
    array_add(*draws.quads, Quad_Vertex.{ndc_a, uv_ul, uv_lr, {0,0}, color_a, rounding, 0, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_b, uv_ur, uv_lr, {1,0}, color_b, rounding, 0, 0, 0});
    array_add(*draws.quads, Quad_Vertex.{ndc_d, uv_lr, uv_lr, {1,1}, color_d, rounding, 0, 0, 0});   
}

draw_line_2d :: (begin: Vector2, end: Vector2, color: Color4f, width := 1.0) {
    using engine.renderer;

    diff  := normalize(end - begin);
    ortho := Vector2.{-diff.y, diff.x};
    a     := begin + ortho * (width * 0.5);
    d     := begin - ortho * (width * 0.5);
    b     := end   + ortho * (width * 0.5);
    c     := end   - ortho * (width * 0.5);

    draw_quad_2d(a, b, c, d, color);
}

// -----------------------------------------------------------------------------------
// -------------------------------------------------------------------------------- 3D

// lines whose color has alpha < 255 are blended
draw_line :: (begin: Vector3, end: Vector3, color: Color4b, width := 1.0, draw_in_front := false, time := 0.0) {
    using engine.renderer;
    render_check(!currently_updating_renderer, level=.HIGH);
    draw := Line_Draw.{begin, end, color, width, in_front_layer(draw_in_front)};
    if time > 0 {
        array_add(*draws.timed_lines, .{draw = draw, time_remaining = time});
    } else {
        array_add(*draws.lines, draw);
    }
}

draw_circle :: (center: Vector3, radius: float32, up: Vector3, right: Vector3, color: Color4b, line_width := 1.0, segment_count := 16, draw_in_front := false, time := 0.0) {
    render_check(segment_count >= 3);

    inv_segment_count := 1.0 / cast(float) segment_count;
    radius_position := center + right * radius;

    for 1..segment_count {
        radians := (cast(float) it * inv_segment_count) * 2.0 * PI;
        sin_x, cos_x := sin_cos(radians);
        next_radius_position := center + right * (radius * cos_x) + up * (radius * sin_x);

        draw_line(radius_position, next_radius_position, color, line_width, draw_in_front, time);
        draw_line(center, next_radius_position, color, line_width, draw_in_front, time);

        radius_position = next_radius_position;
    }
}

draw_circle :: inline (center: Vector3, radius: float32, orientation: Quaternion, color: Color4b, line_width := 1.0, segment_count := 16, draw_in_front := false, time := 0.0) {
    draw_circle(center, radius, get_up_direction(orientation), get_right_direction(orientation), color, line_width, segment_count, draw_in_front, time);
}

draw_triangle :: (a: Vector3, b: Vector3, c: Vector3, color: Color4b, line_width := 1.0, draw_in_front := false, time := 0.0) {
    draw_line(a, b, color, line_width, draw_in_front, time);
    draw_line(b, c, color, line_width, draw_in_front, time);
    draw_line(c, a, color, line_width, draw_in_front, time);
}

draw_rectangle :: (center: Vector3, half_width: float, half_height: float, up: Vector3, right: Vector3, color: Color4b, line_width := 1.0, draw_in_front := false, time := 0.0) {
    ul := center + up * half_height - right * half_width;
    ur := center + up * half_height + right * half_width;
    ll := center - up * half_height - right * half_width;
    lr := center - up * half_height + right * half_width;
    draw_line(ul, ur, color, line_width, draw_in_front, time);
    draw_line(ur, lr, color, line_width, draw_in_front, time);
    draw_line(lr, ll, color, line_width, draw_in_front, time);
    draw_line(ll, ul, color, line_width, draw_in_front, time);
}

draw_box :: (center: Vector3, extent: Vector3, up: Vector3, right: Vector3, forward: Vector3, color: Color4b, line_width := 1.0, draw_in_front := false, time := 0.0) {
    top_center := center + up * extent.z;
    bot_center := center - up * extent.z;

    top_a := top_center + forward * extent.y - right * extent.x;
    top_b := top_center + forward * extent.y + right * extent.x;
    top_c := top_center - forward * extent.y - right * extent.x;
    top_d := top_center - forward * extent.y + right * extent.x;

    bot_a := bot_center + forward * extent.y - right * extent.x;
    bot_b := bot_center + forward * extent.y + right * extent.x;
    bot_c := bot_center - forward * extent.y - right * extent.x;
    bot_d := bot_center - forward * extent.y + right * extent.x;

    draw_line(top_a, top_b, color, line_width, draw_in_front, time);
    draw_line(top_b, top_d, color, line_width, draw_in_front, time);
    draw_line(top_d, top_c, color, line_width, draw_in_front, time);
    draw_line(top_c, top_a, color, line_width, draw_in_front, time);

    draw_line(bot_a, bot_b, color, line_width, draw_in_front, time);
    draw_line(bot_b, bot_d, color, line_width, draw_in_front, time);
    draw_line(bot_d, bot_c, color, line_width, draw_in_front, time);
    draw_line(bot_c, bot_a, color, line_width, draw_in_front, time);

    draw_line(top_a, bot_a, color, line_width, draw_in_front, time);
    draw_line(top_b, bot_b, color, line_width, draw_in_front, time);
    draw_line(top_c, bot_c, color, line_width, draw_in_front, time);
    draw_line(top_d, bot_d, color, line_width, draw_in_front, time);
}

// draw_portion < 1 means only draw that portion of the cylinder.
draw_cylinder :: (center: Vector3, radius: float32, height: float32, up: Vector3, right: Vector3, color: Color4b, line_width := 1.0, segment_count := 16, draw_in_front := false, time := 0.0, draw_portion := 1.0) {
    render_check(segment_count >= 3);
    render_check(draw_portion >= 0 && draw_portion <= 1);

    fore := cross(up, right);

    half_height := height * 0.5;
    inv_segment_count := 1.0 / cast(float) segment_count;
    radius_position := center + right * radius;

    up_offset := up * half_height;
    up_center   := center + up_offset;
    down_center := center - up_offset;

    for 1..segment_count {
        radians := (cast(float) it * inv_segment_count) * (2.0 * PI * draw_portion);
        sin_x, cos_x := sin_cos(radians);
        next_radius_position := center + right * (radius * cos_x) + fore * (radius * sin_x);

        up_radius_position        := radius_position + up_offset;
        up_next_radius_position   := next_radius_position + up_offset;
        down_radius_position      := radius_position - up_offset;
        down_next_radius_position := next_radius_position - up_offset;

        // top circle
        draw_line(up_radius_position, up_next_radius_position, color, line_width, draw_in_front, time);
        draw_line(up_center, up_next_radius_position, color, line_width, draw_in_front, time);

        // bottom circle
        draw_line(down_radius_position, down_next_radius_position, color, line_width, draw_in_front, time);
        draw_line(down_center, down_next_radius_position, color, line_width, draw_in_front, time);

        // side
        draw_line(up_radius_position, down_radius_position, color, line_width, draw_in_front, time);

        radius_position = next_radius_position;
    }
}

draw_cylinder :: inline (center: Vector3, radius: float32, height: float32, orientation: Quaternion, color: Color4b, line_width := 1.0, segment_count := 16, draw_in_front := false, time := 0.0) {
    draw_cylinder(center, radius, height, get_up_direction(orientation), get_right_direction(orientation), color, line_width, segment_count, draw_in_front, time);
}

draw_sphere :: (center: Vector3, radius: float32, color: Color4b, line_width := 1.0, segment_count := 12, draw_in_front := false, time := 0.0) {
    draw_capsule(center, radius, 0, {z=1}, {x=1}, color, line_width, segment_count, draw_in_front, time);
}

draw_capsule :: (center: Vector3, radius: float32, half_height: float32, up: Vector3, right: Vector3, color: Color4b, line_width := 1.0, segment_count := 8, draw_in_front := false, time := 0.0, draw_portion := 1.0) {
    MAX_SEGMENTS :: 64;
    render_check(segment_count >= 3 && segment_count <= MAX_SEGMENTS);
    render_check(draw_portion >= 0 && draw_portion <= 1);

    fore := cross(up, right);

    inv_segment_count := 1.0 / cast(float) segment_count;
    radius_direction := right;
    radius_position := center + radius_direction * radius;

    up_offset := up * max((half_height - radius), 0);

    MAX_VERTICAL_SEGMENT_COUNT :: #run div_ceil(MAX_SEGMENTS, 2) + 1;
    vertical_segment_count := div_ceil(segment_count, 2)+1;
    vertical_segment_cos_values := make_local_static_array(float, MAX_VERTICAL_SEGMENT_COUNT, vertical_segment_count, id="0");
    vertical_segment_sin_values := make_local_static_array(float, MAX_VERTICAL_SEGMENT_COUNT, vertical_segment_count, id="1");

    for < 1..vertical_segment_cos_values.count {
        norm_angle := cast(float) it / vertical_segment_count;
        vertical_segment_sin_values[it-1], vertical_segment_cos_values[it-1] = sin_cos(norm_angle * PI * 0.5);
        vertical_segment_sin_values[it-1] *= radius;
        vertical_segment_cos_values[it-1] *= radius;
    }

    for 1..segment_count+1 {
        radians := (cast(float) it * inv_segment_count) * (2.0 * PI * draw_portion);
        sin_x, cos_x := sin_cos(radians);
        next_radius_direction := right * cos_x + fore * sin_x;
        next_radius_position  := center + next_radius_direction * radius;

        if half_height - radius > 0 {
            up_radius_position        := radius_position + up_offset;
            up_next_radius_position   := next_radius_position + up_offset;
            down_radius_position      := radius_position - up_offset;
            down_next_radius_position := next_radius_position - up_offset;
            // top circle
            draw_line(up_radius_position, up_next_radius_position, color, line_width, draw_in_front, time);
            // bottom circle
            draw_line(down_radius_position, down_next_radius_position, color, line_width, draw_in_front, time);
            // side
            draw_line(up_radius_position, down_radius_position, color, line_width, draw_in_front, time);
        } else {
            // draw the belt of the sphere
            draw_line(radius_position, next_radius_position, color, line_width, draw_in_front, time);
        }

        vertical_position_up   := center + radius_direction * radius + up_offset;
        vertical_position_down := center + radius_direction * radius - up_offset;

        for 0..vertical_segment_cos_values.count-1 {
            sin_factor := vertical_segment_sin_values[it];
            cos_factor := vertical_segment_cos_values[it];

            next_vertical_position_up := center + radius_direction * cos_factor + up * sin_factor + up_offset;
            next_ring_position_up     := center + next_radius_direction * cos_factor + up * sin_factor + up_offset;

            next_vertical_position_down := center + radius_direction * cos_factor - up * sin_factor - up_offset;
            next_ring_position_down     := center + next_radius_direction * cos_factor - up * sin_factor - up_offset;

            draw_line(vertical_position_up, next_vertical_position_up, color, line_width, draw_in_front, time);
            draw_line(next_vertical_position_up, next_ring_position_up, color, line_width, draw_in_front, time);

            draw_line(vertical_position_down, next_vertical_position_down, color, line_width, draw_in_front, time);
            draw_line(next_vertical_position_down, next_ring_position_down, color, line_width, draw_in_front, time);

            vertical_position_up = next_vertical_position_up;
            vertical_position_down = next_vertical_position_down;
        }

        radius_direction = next_radius_direction;
        radius_position  = next_radius_position;
    }
}

draw_raycast :: (result: Raycast_Result, origin_color := COLOR4F_MAGENTA, miss_ray_color := COLOR4F_BLUE, hit_ray_color := COLOR4F_RED, hit_marker_radius := 0.02, line_width := 4.0, draw_in_front := false, time := 10.0) {
    ray_normal: Vector3;

    if is_normalized(result.hit_normal) {
        ray_normal = result.hit_normal;
    } else {
        ray_normal = normalize(result.ray_destination - result.ray_origin);
    }

    ray_right, ray_up: Vector3;
    if abs(ray_normal.z) > 0.95 {
        ray_right = cross(ray_normal, Vector3.{x=1});
    } else {
        ray_right = cross(ray_normal, Vector3.{z=1});
    }
    ray_up = cross(ray_normal, ray_right);

    origin_radius := hit_marker_radius * 0.5;
    draw_circle(result.ray_origin, origin_radius, ray_up, ray_right, to_color4b(origin_color), line_width, 4, draw_in_front, time);

    if result.is_hit {
        draw_line(result.ray_origin, result.hit_location, to_color4b(hit_ray_color), line_width, draw_in_front, time);
        draw_circle(result.hit_location, hit_marker_radius, ray_up, ray_right, to_color4b(hit_ray_color), line_width, 4, draw_in_front, time);
    } else {
        draw_line(result.ray_origin, result.ray_destination, to_color4b(miss_ray_color), line_width, draw_in_front, time);
    }
}

// -----------------------------------------------------------------------------------
// ------------------------------------------------------------------------- particles

Particle_Draw :: struct {
    position: Vector3;
    color: Color4b = #run to_color4b(COLOR4F_WHITE);
    scale: float = 1.0;
    texture_index: s32 = -1;
    layer: Draw_Layer;
}

// todo: billboards aren't ported to the new renderer yet. this draws nothing.
draw_particle :: (draw: Particle_Draw) {
}

// -----------------------------------------------------------------------------------

// called after each rendered frame
reset_frame_draws :: () {
    using engine.renderer;
    array_reset_keeping_memory(*draws.lines);
    array_reset_keeping_memory(*draws.quads);
    array_reset_keeping_memory(*draws.glyphs);
    array_reset_keeping_memory(*draws.quad_batches);
    array_reset_keeping_memory(*draws.buffered_glyphs);
    draws.buffered_font = null;
    for *draws.timed_lines {
        it.time_remaining -= unscaled_delta_time;
        if it.time_remaining <= 0 {
            remove it;
        }
    }
}

// get normalized device coordinates
ndc :: inline (window_pos: Vector2, inv_viewport: Vector2) -> ndc_pos: Vector2 {
    norm_pos := window_pos * inv_viewport;
    return norm_pos * 2 - 1;
}

draw_quad_2d_body :: (upper_left: Vector2, lower_right: Vector2, rounding_factor: float, size_dependent_rounding: bool, caller := #scope_caller) -> Scope #expand {
    REFERENCE_CORNER_RADIUS :: 48.0; // todo: resolution dependent?
    REFERENCE_MIN_DIMENSION :: 1000.0;

    uv_ul := Vector2.{};
    uv_lr := lower_right - upper_left;
    uv_ur := Vector2.{uv_lr.x, uv_ul.y};
    uv_ll := Vector2.{uv_ul.x, uv_lr.y};
    min_dim := min(uv_lr.x, uv_lr.y);

    rounding: float = ---;

    if size_dependent_rounding {
        size_factor := min_dim * (1.0 / REFERENCE_MIN_DIMENSION);
        // haven't investigated why, but having rounding decrease by half the relative size delta
        // looks best to my eyes. 
        rounding = 0.5 * (1 + size_factor) * rounding_factor * REFERENCE_CORNER_RADIUS;
    } else {
        rounding = rounding_factor * REFERENCE_CORNER_RADIUS;
    }

    inv_viewport := Vector2.{1,1} / get_window_viewport();

    ndc_ul := ndc(upper_left, inv_viewport);
    ndc_lr := ndc(lower_right, inv_viewport);
    ndc_ur := Vector2.{ndc_lr.x, ndc_ul.y};
    ndc_ll := Vector2.{ndc_ul.x, ndc_lr.y};

    generated_scope :: #scope_make(caller);
    #scope_bind(generated_scope)(uv_ul, uv_lr, uv_ur, uv_ll, min_dim, rounding, ndc_ul, ndc_lr, ndc_ur, ndc_ll);

    return,macro_constant generated_scope;
}

set_quad_draw_mode :: inline (mode: Quad_Draw_Mode, glyph_font: VkDeviceAddress = 0) {
    using engine.renderer;
    if draws.quad_batches.count > 0 {
        last := draws.quad_batches[draws.quad_batches.count-1];
        if last.mode == mode && last.glyph_font == glyph_font return;
    }
    first_vertex := ifx mode == .FONT then draws.glyphs.count * 6 else draws.quads.count;
    array_add(*draws.quad_batches, .{mode = mode, first_vertex = xx first_vertex, glyph_font = glyph_font});
}
