index_2d_to_1d :: inline (index: Vector2i, width: int) -> int {
    return index.y * width + index.x;
}

index_1d_to_2d :: inline (index: int, width: int) -> Vector2i {
    return {xx (index / width), xx (index % width)};
}

index_1d_to_2d_pow2_width :: inline (index: int, $width: int) -> Vector2i {
    shift :: #run shift_for_power_of_two_mul_or_div(width);
    return {xx (index >> shift), xx (index & (width-1))};
}

Gen_Ref :: struct {
    index: s32;
    generation: u32;
}

operator == :: (a: Gen_Ref, b: Gen_Ref) -> bool {
    return a.index == b.index && a.generation == b.generation;
}

Version :: struct {
    #overlay(bytes[0]) major: u32; 
    #overlay(bytes[4]) minor: u32;
    #overlay(bytes[8]) patch: u32;
    bytes: [12]u8 #align(4);
};
