// -- sections --
// Misc Metaprogramming
// Enumarray

// -----------------------------------------------------------------------------------
// -------------------------------------------------------------- Misc Metaprogramming

Error_Response :: enum u8 {
    FAIL;
    WARN;
    IGNORE;
}

scope_set_var :: (var: *$T, value: T, caller := #scope_caller) #expand {
    // var_ptr := #insert #run tprint("*caller.%", var_name);
    var_cache := var.*;
    var.* = value;
    defer,scope(caller) var.* = var_cache;
}

aligned_offset :: inline (base_offset: int, size: int, count: int, align_after: int) -> int {
    total_size := base_offset + size * count;
    return ((total_size - 1) / align_after + 1) * align_after;
}

Virtual_Meminit_Proc :: #type (mem: *void);

get_virtual_meminit :: ($T: Type) -> Virtual_Meminit_Proc {
    ini :: initializer_of(T);
    #if ini {
        return (mem: *void) { ini :: initializer_of(T); ini(cast(*T)mem); };
    } else {
        return (mem: *void) { memset(mem, 0, size_of(T)); };
    }
}

meminit :: inline (component: *$T) {
    ini :: initializer_of(T);
    #if ini {
        inline ini(component);
    } else {
        memset(component, 0, size_of(T));
    }
}

code_string :: ($code: Code) -> string #expand {
    builder: String_Builder;
    assert(Program_Print.print_expression(*builder, compiler_get_nodes(code)));
    return builder_to_string(*builder);
}

Closure_One_Param :: struct {
    proc: (Any);
    param: Any;
    allocator: Allocator;
}

make_closure :: (proc: (Any), param: $T) -> Closure_One_Param {
    closure: Closure_One_Param;
    closure.proc = proc;
    closure.param.value_pointer = alloc(size_of(T));
    memcpy(closure.param.value_pointer, *param, size_of(T));
    closure.param.type = type_info(T);
    closure.allocator = context.allocator;
    return closure;
}

free_closure :: (closure: *Closure_One_Param) {
    free(closure.param.value_pointer,, closure.allocator);
    closure.* = {};
}

call :: inline (closure: Closure_One_Param) {
    closure.proc(closure.param);
}

align_of :: inline ($T: Type) -> int {
    return align_of(T.(*Type_Info));
}

align_of :: (info: *Type_Info, max_depth := 50, max_align := S64_MAX) -> int {
    auto_release_temp();
    engine_check(max_depth >= 1, level=.HIGH);

    if max_align <= 1 {
        return 1;
    }

    align := 1;

    Stack_Item :: struct {
        info: *Type_Info;
        member: s32;
    }

    type_stack: [..]Stack_Item;
    type_stack.allocator = temp;
    array_reserve(*type_stack, max_depth + 1);

    array_add(*type_stack, {info, 0});

    while type_stack.count > 0 {
        top   := *type_stack[type_stack.count-1];
        depth := type_stack.count; 

        if top.info.type == {
        case .INTEGER;      #through;
        case .FLOAT;        #through;
        case .POINTER;      #through;
        case .PROCEDURE;    #through;
        case .ENUM;         #through;
        case .BOOL;
            align = max(align, top.info.runtime_size);
        case .STRING;
            align = max(align, size_of(*u8));
        case .STRUCT;
            top_info_struct := cast(*Type_Info_Struct) top.info;
            if top.member < top_info_struct.members.count && depth + 1 <= max_depth {
                array_add(*type_stack, {top_info_struct.members[top.member].type, 0});
                top.member += 1;
                continue;
            }
        case .ARRAY;
            top_info_array := cast(*Type_Info_Array) top.info;
            if top_info_array.array_type == .FIXED {
                if top.member == 0 && depth + 1 <= max_depth {
                    array_add(*type_stack, {top_info_array.element_type, 0});
                    top.member += 1;
                    continue;
                }
            } else {
                align = max(align, size_of(*u8));
                align = max(align, size_of(int));
            }
        case;
        }

        // only use case I can think of is early-out at, say, 8 bytes. might be worth it.
        if align >= max_align {
            align = max_align;
            break;
        }

        type_stack.count -= 1;
    }

    return align;
}

run_or_return_failure :: ($proc_call: Code, do_log := false, do_log_error := true, flags: Log_Flags=0, loc := #caller_location) #expand {
    proc_name :: #run code_string(proc_call);
    if do_log then log("running %", proc_name, flags=flags, loc=loc);
    run_success := #insert proc_call;
    if !run_success {
        if do_log_error then log("% returned false", proc_name, flags=flags|.ERROR, loc=loc);
        #if BREAK_ON_RUN_OR_RETURN_FAILURE {
            debug_break();
        }
        return,invoker false;
    }
}

engine_run_or_return_failure :: ($code: Code, flags: Log_Flags=0, $log_proc: Engine_Log_Procedure = engine_log, $fail_log_proc: Engine_Log_Procedure = engine_error, loc := #caller_location) #expand #no_debug {
    code_str :: #run code_string(code);
    #if log_proc {
        log_proc("running %", code_str, flags=flags, loc=loc);
    }
    run_success := #insert code;
    if !run_success {
        #if fail_log_proc {
            fail_log_proc("% returned false", code_str, flags=flags, loc=loc);
        }
        #if BREAK_ON_RUN_OR_RETURN_FAILURE {
            debug_break();
        }
        return,invoker false;
    }
}

get_struct_field :: (s: *$struct_type, $field_type: Type) -> *field_type {
    field_offset : int : #run -> int {
        tinfo := cast(*Type_Info) struct_type;
        engine_check(tinfo.type == .STRUCT, level=.HIGH);
        tinfo_struct := cast(*Type_Info_Struct) tinfo;

        for member : tinfo_struct.members {
            if ((*member.type).(*Type)).* == field_type {
                return member.offset_in_bytes;
            }
        }
        return -1;
    }

    #if field_offset == -1 {
        return null;
    } else {
        field_ptr := cast(*field_type) ((cast(*u8) s) + field_offset);
        return field_ptr;
    }
}

collect_offsets :: (struct_type: *Type_Info, field_type: *Type_Info) -> []int {
    assert(struct_type.type == .STRUCT);
    
    TInfo_Stack_Item :: struct {
        info: *Type_Info_Struct;
        field: int;
        offset: int;
    };

    stack   := make_dynamic_array(TInfo_Stack_Item, 8,, temp);
    offsets := make_dynamic_array(int, 8,, temp);
    array_add(*stack, {cast(*Type_Info_Struct) struct_type, 0, 0});

    cur_offset: int;

    while stack.count > 0 {
        item := *stack[stack.count-1];
        if item.field >= item.info.members.count {
            cur_offset -= item.offset;
            stack.count -= 1;
            continue;
        }

        field_info := item.info.members[item.field];
        item.field += 1;

        if field_info.type == field_type {
            array_add(*offsets, field_info.offset_in_bytes + cur_offset);
        }

        if field_info.type.type == .STRUCT {
            array_add(*stack, {cast(*Type_Info_Struct) field_info.type, 0, field_info.offset_in_bytes});
            cur_offset += field_info.offset_in_bytes;
        }
    }

    return offsets;
}

// because T2 == *T1 is valid syntax in only one situation I've seen.
type_2_is_pointer_to_type_1 :: (T1: Type, T2: Type) -> bool {
    tinfo_ptr := cast(*Type_Info_Pointer) T2;
    if tinfo_ptr.type != .POINTER then return false;
    return tinfo_ptr.pointer_to == cast(*Type_Info) T1;
}

// true if 'type' is 'base', or reaches 'base' through a chain of '#as' struct members.
is_subtype_of :: (type: Type, base: Type) -> bool {
    return is_subtype_of(cast(*Type_Info) type, cast(*Type_Info) base);
}

is_subtype_of :: (info: *Type_Info, base: *Type_Info) -> bool {
    if info == base return true;
    if info.type != .STRUCT return false;

    struct_info := cast(*Type_Info_Struct) info;
    for member : struct_info.members {
        if !(member.flags & .AS) || (member.flags & .CONSTANT) continue;
        if is_subtype_of(member.type, base) return true;
    }
    return false;
}

// recursively search for a field within a struct and retrieve its offset.
// does not dive into pointers, because that jumps to another hypothetical place in memory,
// invalidating the offset calculation.
// if returns -1, no matching field was found.
find_field_offset :: (struct_type: *Type_Info, field_path: string, field_type: *Type_Info, max_depth := S64_MAX) -> int {
    Find_Offset :: struct { 
        path: string; 
        type: *Type_Info; 
        offset: int = -1; 
        found: bool; 
    };
    data := Find_Offset.{path=field_path, type=field_type};

    visitor := (visit: *Struct_Visit, data: *Find_Offset) -> Struct_Visitor_Command {
        if view_string(visit.path) == data.path && visit.member.type == data.type {
            data.found = true;
            data.offset = 0;
            for visit.parent_stack {
                if it.member {
                    data.offset += xx it.member.offset_in_bytes;
                }
            }
            data.offset += xx visit.member.offset_in_bytes;
            return .EXIT;
        }
        return .PUSH_MEMBER_OR_CONTINUE;
    }

    struct_visit(struct_type, *data, xx visitor, {visit_pointers=false, max_depth=max_depth});
    return data.offset;
}

Struct_Visit_Item :: struct {
    data: *u8;
    info: *Type_Info;
    // only set if this is a struct member field (so, for everything except parent_stack[0])
    member: *Type_Info_Struct_Member; 
    // only set if this is a pointer field
    pointer: *Type_Info_Pointer; 
    iter_index: int;
    iter_index_matching_options: int;
}

Struct_Visit :: struct {
    using item: Struct_Visit_Item;
    parent_stack: []Struct_Visit_Item;
    path: *String_Stack;
}

Struct_Visitor_Command :: enum {
    CONTINUE;
    PUSH_MEMBER_OR_CONTINUE;
    POP_PARENT;
    EXIT;
}

Struct_Visitor :: #type (visit_data: *Struct_Visit, user_data: *void) -> command: Struct_Visitor_Command;

Struct_Visit_Options :: struct {
    visit_pointers := true;
    visit_only_non_null_pointers := true;
    visit_procedures := false;
    visit_constants := false;
    visit_overlays := false;
    max_depth := S64_MAX;
}

// version 1 of struct visit = traverse a struct's type using an instance of the struct.
// while traversing the type you can query the instance.
struct_visit :: (struct_data: *$T, user_data: *void, visitor: Struct_Visitor, options: Struct_Visit_Options = {}) #modify { return T != Type_Info; } {
    parent_stack: [..]Struct_Visit_Item;
    if #compile_time {
        parent_stack.allocator = temp;
    }
    array_reserve(*parent_stack, 16);

    cur_parent_tinfo := cast(*Type_Info_Struct) type_info(T);
    engine_check(cur_parent_tinfo.type == .STRUCT);
    array_add(*parent_stack, {xx struct_data, cur_parent_tinfo, null, null, 0, 0});
    
    struct_visit_impl(*parent_stack, user_data, visitor, options, true);
}

// version 2 of struct visit = traverse a struct's type without any struct data.
// no instance to query while traversing the type.
// options.visit_only_non_null_pointers is ignored in this variant.
struct_visit :: (struct_type: *Type_Info, user_data: *void, visitor: Struct_Visitor, options: Struct_Visit_Options = {}) {
    parent_stack: [..]Struct_Visit_Item;
    if #compile_time {
        parent_stack.allocator = temp;
    }
    array_reserve(*parent_stack, 16);
    
    engine_check(struct_type.type == .STRUCT);
    array_add(*parent_stack, {null, struct_type, null, null, 0, 0});

    struct_visit_impl(*parent_stack, user_data, visitor, options, false);
}

#scope_module

// reducing code bloat by doing this part without generics
struct_visit_impl :: no_inline (parent_stack: *[..]Struct_Visit_Item, user_data: *void, visitor: Struct_Visitor, options: Struct_Visit_Options, valid_data: bool) {
    path: String_Stack;
    init(*path);
    defer free_stack(*path);

    while parent_stack.count > 0 {
        cur_parent := *parent_stack.*[parent_stack.count-1];
        cur_parent_info := cast(*Type_Info_Struct) cur_parent.info;

        if cur_parent.iter_index == cur_parent_info.members.count {
            parent_stack.count -= 1;
            if path.sizes.count > 0 {
                pop(*path);
            } else {
                engine_check(parent_stack.count == 0);
            }
            continue;
        }

        command: Struct_Visitor_Command = .CONTINUE;

        while cur_parent.iter_index < cur_parent_info.members.count {
            defer cur_parent.iter_index += 1;
            member := *cur_parent_info.members[cur_parent.iter_index];

            if !options.visit_constants  && (member.flags & .CONSTANT) != 0 {
                continue;
            }
            if !options.visit_overlays   && (member.flags & .OVERLAY) != 0 {
                continue;
            }
            if !options.visit_procedures && member.type.type == .PROCEDURE {
                continue; 
            }

            use_info := member.type;
            member_data: *u8;
            if valid_data {
                member_data = cur_parent.data + member.offset_in_bytes;
            }

            pointer_info: *Type_Info_Pointer;
            if use_info.type == .POINTER {
                if !options.visit_pointers {
                    continue;
                }

                pointer_info = cast(*Type_Info_Pointer) use_info;
                use_info = pointer_info.pointer_to;

                if valid_data {
                    member_data = (cast(**u8) member_data).*;
                    if options.visit_only_non_null_pointers && member_data == null {
                        continue;
                    }
                }
            }

            defer cur_parent.iter_index_matching_options += 1;

            {
                if path.sizes.count == 0 {
                    push(*path, member.name);
                } else {
                    push(*path, ".%", member.name);
                }
                defer pop(*path);

                visit_data := Struct_Visit.{
                    item = {xx member_data, use_info, member, pointer_info, 0, 0},
                    parent_stack = parent_stack.*,
                    path = *path
                };

                command = visitor(*visit_data, user_data);
            }

            if command == {
            case .PUSH_MEMBER_OR_CONTINUE;
                if parent_stack.count < options.max_depth && use_info.type == .STRUCT && (!valid_data || member_data != null) {
                    if path.sizes.count == 0 {
                        push(*path, "%", member.name);
                    } else {
                        push(*path, ".%", member.name);
                    }
                    array_add(parent_stack, {member_data, use_info, member, pointer_info, 0, 0});
                    break;
                }
            case .POP_PARENT;
                break;
            case .EXIT;
                return;
            }
        }
    }
}

#scope_export

// -----------------------------------------------------------------------------------
// ------------------------------------------------------------------------- Enumarray

// for generating an enum and array parallel to each other. I really don't like maintaining order between the enum and the array.
//
// usage:
//
// Some_Struct :: struct { a: int; };
//
// EXAMPLE_CREATE_INFOS :: EnumArray_Create_Info.[
//      "ENUM_VALUE_1", .{
//          a=1
//      },
//      "ENUM_VALUE_2", .{
//          a=500
//      }
// ];
// 
// #insert #run generate_parallel_enum_and_array(..EXAMPLE_CREATE_INFOS, "Some_Enum", u8, "Some_Structs", Some_Struct, true);
//
// this will generate...
//
// Some_Enum :: { ENUM_VALUE_1; ENUM_VALUE_2; }  
// Some_Structs :: Some_Struct.[.{a=1}, .{a=500}];
// 

Enumarray_Create_Info :: struct {
    name: string;
    props: Code;
}

generate_parallel_enum_and_array :: ($create_infos: ..Enumarray_Create_Info, enum_name: string, $enum_backing_type: Type, array_name: string, $array_item_type: Type, array_is_constant: bool) -> string {
    return generate_parallel_enum_and_array(..create_infos, enum_name, enum_backing_type, array_name, #run tprint("%", array_item_type), array_is_constant);
}

generate_parallel_enum_and_array :: ($create_infos: ..Enumarray_Create_Info, enum_name: string, $enum_backing_type: Type, array_name: string, $array_item_type_name: string, array_is_constant: bool) -> string {
    builder: String_Builder;
    print_to_builder(*builder, "% :: enum % {\n", enum_name, enum_backing_type);
    for create_infos {
        print_to_builder(*builder, "\t%;\n", it.name);
    }
    print_to_builder(*builder, "}\n\n");

    assignment_operator := ifx array_is_constant then "::" else ":=";
    print_to_builder(*builder, "% % %.[\n", array_name, assignment_operator, array_item_type_name);

    for create_infos {
        code_str := code_string(it.props);
        for *c : code_str {
            if c.* == #char ";" {
                c.* = #char " ";
            }
            if c.* == #char "\n" {
                c.* = #char " ";
            }
        }
        if it_index == create_infos.count - 1 {
            print_to_builder(*builder, "\t%\n", code_str);
        } else {
            print_to_builder(*builder, "\t%,\n", code_str);
        }
    }
    print_to_builder(*builder, "];");
    
    out_str := builder_to_string(*builder);
    return out_str;
}

// Copyright (c) 2026 Trace Myers
// Licensed under the MIT License. See LICENSE file in the project root for license information.
