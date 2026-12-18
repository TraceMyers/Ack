// 1. drop this file into your new project folder 
// 2. make sure Ack! is either in your project's modules/ folder, or in the jai installation's modules, or symlinked there. if it's in a special folder, add it in configure_import_path.
// 3. make src/main.jai in the project. import "Ack!" there.
// 4. run 'jai example_metaprogram.jai' in the terminal
// 5. it compiles? Ack! Now what?

// default options. can be overriden with command line args
run_after_build     := true;
run_tests           := false;
add_overflow_check  := false;
arithmetic_overflow := type_of(Build_Options.arithmetic_overflow_check).OFF;
optimization        := Optimization_Type.DEBUG;
backend             := type_of(Build_Options.backend).LLVM;
debugger            := false;
exe_name            := "my_game";

testing_args: [..]string;

#run {
    set_build_options_dc({do_output=false});

    build_success := build_game();
    if build_success && run_after_build {
        run_game();
    }
}

build_game :: () -> success: bool {
    w := compiler_create_workspace();
    configure_build_options(w);

    make_directory_if_it_does_not_exist("bin");

    // kill the game in an existing raddbg instance so the linker can overwrite the exe
    if debugger && run_after_build && raddbg_is_running() {
        run_command("raddbg", "--ipc", "kill_all");
    }

    compiler_begin_intercept(w);

    testing_plugin: *Metaprogram_Plugin;
    if run_tests {
        testing_plugin = get_testing_plugin();
        testing_plugin.init(testing_plugin, testing_args);
    }
    
    print("\nbuilding game at optimization level %...\n\n", optimization);

    if debugger {
        // allowing for all of the levels of optimization gives more options for debugging,
        // particularly in cases where the bug exists in an optimized build, but not an
        // unoptimized one. but, for now, i want to make sure that if i'm making an optimized
        // build, that I'm not accidentally leaving breakpoints in.
        assert(optimization == .VERY_DEBUG || optimization == .DEBUG);
        add_build_string("breakpoint :: () #expand #no_debug { debug_break(); }\n", w);
        add_build_string("breakpoint_if :: (condition: bool) #expand #no_debug { if condition then debug_break(); }\n", w);
    } else {
        add_build_string("breakpoint :: () {}\n", w);
        add_build_string("breakpoint_if :: (#discard condition: bool) {}\n", w);
    }

    add_build_file("src/main.jai", w);

    while true {
        msg := compiler_wait_for_message();

        if run_tests {
            testing_plugin.message(testing_plugin, msg);
        }

        if msg.kind == {
        case .PHASE;
            if !generated_code {
                msg_phase := cast(*Message_Phase) msg;
                if msg_phase.phase == .TYPECHECKED_ALL_WE_CAN {
                    // generate code here
                    generated_code = true;
                }
            }
        case .COMPLETE;
            msg_complete := cast(*Message_Complete) msg;
            if msg_complete.error_code != .NONE {
                log("compiler error: %. exiting...", msg_complete.error_code);
                return false;
            } else break;
        }
    }

    compiler_end_intercept(w);
    return true;
}

configure_build_options :: (w: Workspace) {
    build_options := get_build_options(w);

    configure_import_path(*build_options);
    process_command_line_arguments(w, *build_options); 

    build_options.output_type = .EXECUTABLE;
    build_options.entry_point_name = "main";
    build_options.output_executable_name = exe_name;
    build_options.output_path = "bin";
    build_options.intermediate_path = "intermediate";
    build_options.write_added_strings = true;
    build_options.backend = backend;
    build_options.arithmetic_overflow_check = arithmetic_overflow;

    set_optimization(*build_options, optimization);
    set_build_options(build_options, w);
}

process_command_line_arguments :: (w: Workspace, build_options: *Build_Options)  {
    cl_args := build_options.compile_time_command_line;

    if cl_args.count <= 1 {
        return;
    }
    assert(cl_args[1] == "-");

    backend_set: bool;
    next_arg_maybe_testing_param: bool;

    for arg : array_view(cl_args, 2, cl_args.count-2) {
        if arg == {
        case "-raddbg";
            debugger = true;
        case "-no_raddbg";
            debugger = false;
        case "-very_debug";
            optimization = .VERY_DEBUG;
            arithmetic_overflow = .FATAL;
        case "-debug";
            optimization = .DEBUG;
        case "-release";
            optimization = .VERY_OPTIMIZED;
            if !backend_set {
                backend = .LLVM;
            }
        case "-run";
            run_after_build = true;
        case "-no_run";
            run_after_build = false;
        case "-x64";
            backend = .X64;
            backend_set = true;
        case "-llvm";
            backend = .LLVM;
            backend_set = true;
        case "-test";
            run_tests = true;
            next_arg_maybe_testing_param = true;
        case "-no_test";
            run_tests = false;
        case;
            if next_arg_maybe_testing_param && arg[0] != #char "-" {
                array_add(*testing_args, arg);
            } else {
                assert(false, "invalid parameter %", arg);
            }
        } 
    }
}

configure_import_path :: (build_options: *Build_Options) {
    // new search path
    module_search_path: [..]string;
    // add existing directory paths
    for build_options.import_path {
        array_add(*module_search_path, it);
    }
    // add more paths here if want
    build_options.import_path = module_search_path;
}

run_game :: () {
    print("\nrunning game...\n\n");
    if debugger {
        if raddbg_is_running() {
            // use the existing raddbg instance
            run_command("raddbg", "--ipc", "launch_and_run");
        } else {
            process: Process;
            command_str := tprint("bin\\%.exe", exe_name);
            if !create_process(*process, "raddbg", "--auto_run", command_str, kill_process_if_parent_exits=false) {
                log_error("failed to launch raddbg");
            }
        }
    } else {
        command_str := tprint(".\\bin\\%.exe", exe_name);
        run_command(command_str);
    }
}

raddbg_is_running :: () -> bool {
    _, out := run_command("tasklist", "/FI", "IMAGENAME eq raddbg.exe", "/NH", capture_and_return_output=true);
    return contains(out, "raddbg.exe");
}

generated_code: bool;

#import "Basic";
#import "Compiler";
#import "Process";
#import "String";
#import "File";
// for the testing plugin
#import "Ack!";
