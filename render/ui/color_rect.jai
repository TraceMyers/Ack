// todo: dynamic rects w/ textures

push_ui_rect :: (_anchor: Vector2, _pivot: Vector2, dims: Rect_Vector, offset: Vector2, tex_uv_ul := Vector2.{}, tex_uv_lr := Vector2.{1,1}, name := "") -> Rect {
    using engine.renderer.ui;

    if dynamic_rect_stack.count > 0 {
        engine_check(dims.type == .PIXEL);

        array_add(*dynamic_rect_stack, {_anchor, _pivot, offset, true, style.rect, name});
        push_composite_rect(dims.vector, ..dynamic_rect_stack);

        base := rect_stack.count - dynamic_rect_stack.count;
        for 0..dynamic_rect_stack.count-1 {
            if !dynamic_rect_stack[it].draw {
                continue;
            }
            rect := engine.renderer.ui.rect_stack[base + it];
            entry := *dynamic_rect_stack[it];
            if entry.draw_style.texture.buffer_index != -1 {
                draw_quad_2d(rect.upper_left, rect.upper_left + rect.dimensions, entry.draw_style.texture, entry.draw_style.color, entry.draw_style.rounding, uv_upper_left=tex_uv_ul, uv_lower_right=tex_uv_lr);
            } else {
                if entry.draw_style.multi_color {
                    draw_quad_2d(rect.upper_left, rect.upper_left + Vector2.{x=rect.dimensions.x}, rect.upper_left + Vector2.{y=rect.dimensions.y}, rect.upper_left + rect.dimensions, entry.draw_style.color_a, entry.draw_style.color_b, entry.draw_style.color_c, entry.draw_style.color_d, entry.draw_style.rounding);
                } else {
                    lower_right := rect.upper_left + rect.dimensions;
                    draw_quad_2d(rect.upper_left, lower_right, entry.draw_style.color, entry[it].draw_style.rounding);
                }
            }
        }
        dynamic_rect_stack.count = 0;

        return top_rect();
    }

    rect        := push_rect(_anchor, _pivot, dims, offset, style.rect.padding, hoverable_name=name);
    lower_right := rect.upper_left + rect.dimensions;

    if style.rect.texture.buffer_index != -1 {
        draw_quad_2d(rect.upper_left, lower_right, style.rect.texture, style.rect.color, style.rect.rounding, uv_upper_left = tex_uv_ul, uv_lower_right = tex_uv_lr);
    } else {
        if style.rect.multi_color {
            draw_quad_2d(rect.upper_left, rect.upper_left + Vector2.{x=rect.dimensions.x}, rect.upper_left + Vector2.{y=rect.dimensions.y}, rect.upper_left + rect.dimensions, style.rect.color_a, style.rect.color_b, style.rect.color_c, style.rect.color_d, style.rect.rounding);
        } else {
            draw_quad_2d(rect.upper_left, lower_right, style.rect.color, style.rect.rounding);
        }
    }

    return rect;
}

push_ui_rect :: inline (_anchor: Vector2, dims: Rect_Vector, offset: Vector2, name := "") -> Rect {
    return push_ui_rect(_anchor, _anchor, dims, offset, name=name);
}

push_ui_rect :: inline (_anchor: Vector2, dims: Vector2, offset: Vector2, name := "") -> Rect {
    return push_ui_rect(_anchor, _anchor, {dims, .PIXEL}, offset, name=name);
}

push_ui_rect :: inline (_anchor: Vector2, dims: Rect_Vector, name := "") -> Rect {
    return push_ui_rect(_anchor, _anchor, dims, Vector2.{}, name=name);
}

push_ui_rect :: inline (_anchor: Vector2, dims: Vector2, name := "") -> Rect {
    return push_ui_rect(_anchor, _anchor, {dims, .PIXEL}, Vector2.{}, name=name);
}

Dynamic_Rect_Args :: struct {
    _anchor:    Vector2;
    _pivot:     Vector2;
    offset:     Vector2;
    draw:       bool;
    draw_style: Rect_UI_Style;
    name:       string;
}

push_dynamic_ui_rect :: (_anchor: Vector2, _pivot: Vector2, offset: Vector2, draw := true, name := "") {
    using engine.renderer.ui;
    array_add(*dynamic_rect_stack, {_anchor, _pivot, offset, draw, style.rect, name});
}

push_dynamic_ui_rect :: inline (_anchor: Vector2, offset := Vector2.{}, draw := true, name := "") {
    push_dynamic_ui_rect(_anchor, _anchor, offset, draw, name);
}
