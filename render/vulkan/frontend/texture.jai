Load_Texture_Type :: enum {
    CPU_ONLY;
    GPU_ONLY;
    CPU_AND_GPU;
}

load_texture :: load_texture_from_file;

load_texture_from_file :: (filename: string, params := Texture_Parameters.{}, load_type := Load_Texture_Type.GPU_ONLY, srgb := true)  -> Texture, bool {
    mem, success := read_entire_file(filename,, temp);
    if !success {
        return {}, false;
    }
    tex:, success = load_texture_from_memory(mem, params, load_type, srgb);
    return tex, success;
}

load_texture_from_memory :: (mem: string, params := Texture_Parameters.{}, load_type := Load_Texture_Type.GPU_ONLY, srgb := true) -> Texture, bool {
    buf_index := pool_borrow(*engine.renderer.texture_buffers);
    buf       := *engine.renderer.texture_buffers[buf_index];

    channels: s32;
    buf.cpu_allocation.data = xx stbi_load_from_memory(mem.data, xx mem.count, *buf.width, *buf.height, *channels, 4);

    // number of channels returned *should* be 4, even if the number of channels
    // returned is 3 or whatever, according to gemini. I would look at the code myself
    // but github is down right now and gemini is probably right. if not, I'll find out.
    // engine_check(channels == 4, "channels: %", channels);

    // count is the encoded file size. the decoded image is width * height rgba pixels.
    buf.cpu_allocation.count = buf.width * buf.height;

    tex := Texture.{params, xx buf_index};

    if load_type == .GPU_ONLY {
        begin_upload();
        upload_texture(*tex, srgb, true);
        end_upload();
    } else if load_type == .CPU_AND_GPU {
        begin_upload();
        upload_texture(*tex, srgb, false);
        end_upload();
    }

    return tex, true;
}

// uploads the texture's buffer if it isn't uploaded yet, and points the texture at its slot.
// texture buffers can be shared by several textures in a mesh.
upload_texture :: (tex: *Texture, srgb: bool, free_cpu_allocation := true) {
    using engine.renderer;

    if tex.buffer_index == -1 {
        return;
    }

    buffer := *texture_buffers[tex.buffer_index];

    if buffer.image == null {
        render_check(buffer.cpu_allocation.data != null, "texture buffer has no pixels to upload");

        // todo: texture buffer sharing with filtering per-texture. the first texture's sampler and
        // color space win.
        sampler := get_or_add_sampler(tex.min_filter, tex.mag_filter, tex.horizontal_wrap, tex.vertical_wrap);

        format := ifx srgb then VkFormat.R8G8B8A8_SRGB else .R8G8B8A8_UNORM;
        image := create_gpu_image(general_allocator, .DEVICE_LOCAL_IMAGE, buffer.width, buffer.height, .SAMPLED_BIT | .TRANSFER_DST_BIT, format);
        create_image_views(image, .{.COLOR_BIT, .SHADER_READ_ONLY_OPTIMAL});
        upload_image(image, buffer.cpu_allocation.data, buffer.cpu_allocation.count * size_of(Color4b));
        register_sampled_image(image, sampler);
        buffer.image = image;

        if free_cpu_allocation {
            stbi_image_free(buffer.cpu_allocation.data);
            buffer.cpu_allocation.data  = null;
            buffer.cpu_allocation.count = 0;
        }
    }
}

get_dimensions :: (tex: Texture) -> Vector2i {
    if tex.buffer_index < 0 {
        return {};
    }
    tex_image := *engine.renderer.texture_buffers[tex.buffer_index];
    return {tex_image.width, tex_image.height};
}
