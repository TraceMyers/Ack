#load "rect.jai";
#load "color_rect.jai";

Rect_UI_Style :: struct {
    // color is default white so that textures render normally by default
    color: Color4f = COLOR4F_WHITE;
    rounding: float;
    padding: [4]float;
    texture: Texture;
    // multi_color = true -> one color per vertex. for axis-aligned quads,
    color_a: Color4f; // upper left
    color_b: Color4f; // upper right
    color_c: Color4f; // lower left
    color_d: Color4f; // lower right
    multi_color: bool;
}

UI_Style :: struct {
    rect: Rect_UI_Style;
}

UI_Style_Memory :: struct {
    offset: u16;
    size:   u16;
    bytes:  [16]u8;
}

UI :: struct {
    rect_stack: [..]Rect;
    dynamic_rect_stack: [..]Dynamic_Rect_Args;
    style: UI_Style;
    style_memories: [..]UI_Style_Memory;
    dev_ui_font: *Font;
    dev_ui_font_pt := 12.0;
    dev_ui_leading := -0.2;
    top_hoverable_name: string;
}

scope_push_ui_style :: ($path: string, value: $T, caller := #scope_caller) #expand {
    push_ui_style(path, value);
    defer,scope(caller) pop_ui_style();
}

// pass the ui.style - relative path to a style field, and the value to replace that field with.
// e.g. push_ui_style("rect.color", Color4f.{r=1});
push_ui_style :: ($path: string, value: $T) {
    #assert(size_of(T) <= UI_Style_Memory.bytes.count);

    using engine.renderer.ui;

    // note the intentional limitation to keep UI_Style from becoming deep:
    // paths to fields can be no deeper than two steps beyond ui.style, e.g. ui.style.rect.color;
    offset :: #run find_field_offset(type_info(UI_Style), path, type_info(T), 2);
    #assert(offset >= 0);

    memory := array_add(*style_memories);
    memory.offset = offset;
    memory.size   = size_of(T);
    field_ptr  := cast(*T) ((cast(*u8) *style) + offset);
    memcpy(memory.bytes.data, field_ptr, size_of(T));
    field_ptr.* = value;
}

pop_ui_style :: (pop_count := 1) {
    using engine.renderer.ui;

    if pop_count <= 0 {
        engine_warning("pop count % probably not intentional", pop_count, flags=.VERBOSE_ONLY);
        return;
    }

    for 0..pop_count-1 {
        memory := style_memories[style_memories.count-1];
        style_memories.count -= 1;
        memcpy((cast(*u8) *style) + memory.offset, memory.bytes.data, memory.size);
    }
}

flip_ui :: () {
    using engine.renderer.ui;
    rect_stack.count = 0;
    dynamic_rect_stack.count = 0;
    top_hoverable_name = "";
    // i think it's ok to have a style memory stack with stuff in it at the top of the frame,
    // but maybe just check it's not leaking with a basic sanity check
    engine_check(style_memories.count < 3_000, "you're at least occasionally calling push_ui_style() without a symmetrical pop_ui_style(). here are some unpopped styles: %", array_view(style_memories, max(style_memories.count - 10, 0), 10));
}
