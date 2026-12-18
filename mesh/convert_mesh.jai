Mesh_Conversion :: struct {
    src: string;
    dst: string;
    // repeatedly use --exclude <node name> to exclude that node
    // repeatedly use --include <node name> to include only those nodes
    // (mutually exclusive with --exclude)
    // --static skips joint/animation extraction entirely
    // --png-level <0-9> zlib level for embedded PNGs (default 6)
    // --max-tex <N> halve textures (2x2 box filter) until both dims <= N
    // (file offsets are int32, so the whole .trm must stay under 2 GiB)
    extra_args: []string;
}

// take a blend, gltf, glb, fbx, obj, dae, stl, ply, usd, usda, usdc, usdz, abc and convert
// it to a trm, which is the static/skeletal mesh + animations format of this engine.
convert_mesh_to_trm :: (conversion: Mesh_Conversion, carve_dst_path := true) -> bool {
    command_args: [..]string;
    command_args.allocator = temp;

    dst_path, dst_path_exists := build_path(conversion.dst, path_must_exist=!carve_dst_path, carve_path=carve_dst_path);

    engine_check(dst_path_exists);
    engine_check(ends_with(dst_path.words[dst_path.words.count-1], ".trm"));

    conversion_script := tprint("%/convert_mesh.py", #filepath);
    array_add(*command_args, "blender", "--background", "--python", conversion_script, "--", conversion.src, conversion.dst);

    for arg : conversion.extra_args {
        array_add(*command_args, arg);
    }

    result, output_str, error_str, timeout := run_command(..command_args);

    if result.exit_code != 0 {
        engine_error("failed conversion. process exit code: '%'. output str: '%'. error str: '%'. timeout: %", result.exit_code, output_str, error_str, timeout);
        return false;
    }

    return true;
}
