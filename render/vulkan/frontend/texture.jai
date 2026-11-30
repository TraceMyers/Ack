Texture_Parameters :: struct {
    mag_filter: Texture_Filter;
    min_filter: Texture_Filter;
    horizontal_wrap: Texture_Wrap;
    vertical_wrap:   Texture_Wrap;
}

load_texture :: load_texture_from_file;

load_texture_from_file :: (filename: string, params := Texture_Parameters.{}) -> Texture, bool {
    mem, success := read_entire_file(filename,, temp);
    if !success {
        return {}, false;
    }
    return load_texture_from_data(mem, params);
}

load_texture_from_memory :: (mem: string, params := Texture_Parameters.{}) -> Texture, bool {
    tex: Texture;

    width, height, channels: s32;
    tex.cpu_allocation.data = xx stbi_load_from_memory(mem.data, mem.count, *width, *height, *channels, 4);
    engine_check(channels == 4);

    // count is the encoded file size. the decoded image is width * height rgba pixels.
    tex.cpu_allocation.count = buf.width * buf.height;

    return xx (context.ack_mesh_texture_buffer_table.count-1);
    offset_to_buffer := read_s32(file, pos);
    if offset_to_buffer == -1 {
        tex.buffer_index = -1;
    } else {
        tex.buffer_index = xx alloc_or_look_up_texture_buffer(file, offset_to_buffer);
    }
    tex.mag_filter      = cast(Texture_Filter) read_s32(file, pos);
    tex.min_filter      = cast(Texture_Filter) read_s32(file, pos);
    tex.horizontal_wrap = cast(Texture_Wrap) read_s32(file, pos);
    tex.vertical_wrap   = cast(Texture_Wrap) read_s32(file, pos);

    return tex, true;
}
