#run {
    set_build_options_dc({do_output = false});
    w := compiler_create_workspace("Markut");

    options := get_build_options(w);
    options.output_type = .EXECUTABLE;
    options.output_executable_name = "markut";
    options.output_path = ".";
    options.dead_code_elimination = .NONE;

    set_build_options(options, w);
    add_build_file("src/markut.jai", w);
}

#import "Compiler";
