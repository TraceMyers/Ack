// in lieu of drawing a perf graph, just gonna do a quick fps counter for now.
// porting perf graph from game can be done aaaaaany time.
dev_ui_draw_performance :: () {
    using engine.renderer;

    ROUNDING         :: 0.3;
    OUTLINE_SIZE     :: 3.0;
    X_WINDOW_PADDING :: 8.0;
    Y_WINDOW_PADDING :: 4.0;
    X_EDGE_PADDING   :: 6.0;
    Y_EDGE_PADDING   :: 4.0;

    window_dims := get_window_viewport();

    cursor: Text_Cursor;
    cursor.font = ui.dev_ui_font;
    cursor.pixels_per_em = points_to_pixels_per_em(ui.dev_ui_font_pt);
    move_pen(*cursor, {window_dims.x - (X_EDGE_PADDING + OUTLINE_SIZE + X_WINDOW_PADDING), Y_EDGE_PADDING + OUTLINE_SIZE + Y_WINDOW_PADDING + cursor.font.vertical_advance * cursor.pixels_per_em * 0.72});
    cursor.justify = .RIGHT;
    cursor.leading = ui.dev_ui_leading;

    dt := smoothed_and_unscaled_delta_time(engine.clock) * 1000;

    print_aligned_float_text :: (fmt: string, name: string, value: float) -> string {
        value_text := tprint("%", FormatFloat.{value=value, trailing_width=1, zero_removal=.NO});
        value_text  = float_text_center_align(value_text, 5, 6);
        if name.count > 0 {
            return tprint(fmt, name, value_text);
        } else {
            return tprint(fmt, value_text);
        }
    }

    print_system_update_times :: (name: string, update: Game_System_Update) -> string, string, string {
        line_1 := print_aligned_float_text( "pre % % ms", name, update.pre_update_time * 1000);
        line_2 := print_aligned_float_text(     "% % ms", name, update.update_time * 1000);
        line_3 := print_aligned_float_text("post % % ms", name, update.post_update_time * 1000);
        return line_1, line_2, line_3;
    }

    line_1 := print_aligned_float_text(       "fps %   ", "", 1000/dt);
    line_2 := print_aligned_float_text("frame time % ms", "", dt);
    line_3, line_4, line_5 := print_system_update_times("input",   engine.settings.input_update);
    line_6, line_7, line_8 := print_system_update_times("physics", engine.settings.physics_update);
    line_9, line_10, line_11 := print_system_update_times("render",  engine.settings.render_update);
    line_12, line_13, line_14 := print_system_update_times("clock",   engine.settings.clock_update);

    buffer_text(*cursor, line_1, true);
    buffer_text(*cursor, line_2, true);
    buffer_text(*cursor, line_3, true);
    buffer_text(*cursor, line_4, true);
    buffer_text(*cursor, line_5, true);
    buffer_text(*cursor, line_6, true);
    buffer_text(*cursor, line_7, true);
    buffer_text(*cursor, line_8, true);
    buffer_text(*cursor, line_9, true);
    buffer_text(*cursor, line_10, true);
    buffer_text(*cursor, line_11, true);
    buffer_text(*cursor, line_12, true);
    buffer_text(*cursor, line_13, true);
    text_size := buffer_text(*cursor, line_14);

    scope_push_ui_style("rect.color", COLOR4F_SKY_BLUE);
    scope_push_ui_style("rect.rounding", ROUNDING);
    scope_push_ui_style("rect.padding", pad_all(OUTLINE_SIZE));

    push_dynamic_ui_rect(anchor(.UPPER_RIGHT), {-X_EDGE_PADDING, Y_EDGE_PADDING});

    blue      := darken(COLOR4F_BLUE, 0.5);
    dark_blue := darken(COLOR4F_BLUE, 0.9);

    scope_push_ui_style("rect.multi_color", true);
    scope_push_ui_style("rect.color_a", dark_blue);
    scope_push_ui_style("rect.color_b", dark_blue);
    scope_push_ui_style("rect.color_c", blue);
    scope_push_ui_style("rect.color_d", blue);
    
    inner_window_size := text_size + Vector2.{X_WINDOW_PADDING, Y_WINDOW_PADDING} * 2;
    push_ui_rect(anchor(.CENTER), inner_window_size);

    draw_buffered_text();
}

#scope_file

float_text_center_align :: (str: string, put_period_at_position: int, target_width: int) -> string {
    for str {
        if it_index >= put_period_at_position {
            break;
        } else if it == #char "." {
            leading_space_count := put_period_at_position - it_index - 1;
            trailing_space_count := max(target_width - (str.count + leading_space_count), 0);
            new_str := alloc_string(leading_space_count + str.count + trailing_space_count,, temp);
            for 0..leading_space_count-1 {
                new_str[it] = #char " ";
            }
            memcpy(new_str.data + leading_space_count, str.data, str.count);
            if trailing_space_count > 0 {
                begin_trailing_spaces := leading_space_count + str.count;
                for begin_trailing_spaces..begin_trailing_spaces+trailing_space_count-1 {
                    new_str[it] = #char " ";
                }
            }
            return new_str;
        }
    }
    return copy_string(str,, temp);
}
