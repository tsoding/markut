CHUNKS_FOLDER                        :: "chunks";
TWITCH_CHAT_DOWNLOADER_CSV_HEADER    :: "time,user_name,user_color,message";
DEFAULT_VIDEO_CODEC                  :: "libx264";
DEFAULT_VIDEO_BITRATE                :: "4000k";
DEFAULT_AUDIO_CODEC                  :: "aac";
DEFAULT_AUDIO_BITRATE                :: "300k";
CHUNK_FILE_EXT                       :: ".mp4";
TWITCH_VOD_FILE_REGEXP_FOR_REPORTING :: "^([0-9]+)-[0-9a-f\\-]+\\.mp4$";
CHUNK_HASH_ABBREV                    :: 11;
MIN_YOUTUBE_CHAPTER_DURATION         : Millis : 10 * 1000;
GIT_HASH :: #run -> string {
    cmd := string.["git", "status", "--porcelain"];
    process_result, output_string := Process.run_command(..cmd, capture_and_return_output = true);
    if process_result.exit_code != 0 {
        log("Command \"%\" failed\n", Process.get_quoted_command_string(cmd));
        return "";
    }

    dirty := output_string.count > 0;

    cmd = string.["git", "rev-parse", "HEAD"];
    process_result, output_string = Process.run_command(..cmd, capture_and_return_output = true);
    if process_result.exit_code != 0 {
        log("Command \"%\" failed\n", Process.get_quoted_command_string(cmd));
        return "";
    }

    sb: String_Builder;
    append(*sb, slice(output_string, 0, 8));
    if dirty then append(*sb, "+");

    return builder_to_string(*sb);
}
BUILD_TIME :: #run get_current_date();
COMPILER_VERSION :: #run -> string {
    #import "Compiler";
    return compiler_get_version_info(null);
}

get_current_date :: () -> string {
    WEEKDAYS :: string.[
        "Sun", "Tue", "Wed",
        "Thu", "Fri", "Sat",
        "Mon",
    ];

    MONTHS :: string.[
        "Jan", "Feb", "Mar",
        "Apr", "May", "Jun",
        "Jul", "Aug", "Sep",
        "Oct", "Nov", "Dec",
    ];

    rawtime: time_t;
    time(*rawtime);
    timeinfo := localtime(*rawtime);

    sb: String_Builder;
    print_to_builder(*sb, "%, ", WEEKDAYS[timeinfo.tm_wday]);
    print_to_builder(*sb, "% ",  formatInt(timeinfo.tm_mday, minimum_digits = 2));
    print_to_builder(*sb, "% ",  MONTHS[timeinfo.tm_mon]);
    print_to_builder(*sb, "% ",  timeinfo.tm_year+1900,);
    print_to_builder(*sb, "%:",  formatInt(timeinfo.tm_hour, minimum_digits = 2));
    print_to_builder(*sb, "%:",  formatInt(timeinfo.tm_min, minimum_digits = 2));
    print_to_builder(*sb, "% ",  formatInt(timeinfo.tm_sec, minimum_digits = 2));
    print_to_builder(*sb, "%",   to_string(timeinfo.tm_zone));
    return builder_to_string(*sb);
}

extract_video_id_from_twitch_vod_file_name :: (name: string) -> string {
    #assert(TWITCH_VOD_FILE_REGEXP_FOR_REPORTING == "^([0-9]+)-[0-9a-f\\-]+\\.mp4$");
    id: string;
    id.data = name.data;
    while name && is_digit(name[0]) {
        id.count += 1;
        shift(*name);
    }
    if !name || name[0] != "-" return "";
    shift(*name);
    while name && (is_digit(name[0]) || ("a"[0] <= name[0] && name[0] <= "f"[0]) || name[0] == "-"[0]) {
        shift(*name);
    }
    if name != ".mp4" return "";
    return id;
}

#run {
    assert(extract_video_id_from_twitch_vod_file_name("2846972015-110240192-87e00ae4-1e15-493b-b9bd-c2931bd84d1c.mkv") == "");
    assert(extract_video_id_from_twitch_vod_file_name("2846972015-110240192-87e00ae4-1e15-493b-b9bd-c2931bd84d1c.mp4") == "2846972015");
}

Chat_Message :: struct {
    nickname: string;
    color:    string;
    text:     string;
}

Chat_Message_Group :: struct {
    time_offset: Millis;
    messages:    [..]Chat_Message;
}

Chunk :: struct {
    start:           Millis;
    end:             Millis;
    loc:             Source_Code_Location;
    input_path:      string;
    chat_log:        [..]Chat_Message_Group;
    blur:            bool;
    unfinished:      bool;
    extra_out_flags: [..]Token;
}

chunk_hash :: (using chunk: Chunk, ctx: Eval_Context) -> string {
    // TASK(20261125-211232): Some sort of subcommand that checks that none of the chunk hashes collide with eath other
    sha1: SHA1;
    sha1_reset(*sha1);
    sha1_process_string(*sha1, join(..ffmpeg_args_to_cut_chunk(ctx, chunk), separator = "\n"));
    return sha1_get_digest_string(*sha1);
}

#run {
    chunk: Chunk;
    ctx: Eval_Context;
    assert(chunk_hash(chunk, ctx) == "9833988157cc9f49367297054c2ef2085b57c6cc");
}

is_valid_chunk_name :: (file_name: string) -> bool {
    if file_name.count != SHA1_SIZE*2 + CHUNK_FILE_EXT.count {
        return false;
    }

    if !ends_with(file_name, CHUNK_FILE_EXT) {
        return false;
    }

    for i: 0..SHA1_SIZE*2-1 {
        c := file_name[i];
        if !("0"[0] <= c && c <= "9"[0]) && !("a"[0] <= c && c <= "f"[0]) {
            return false;
        }
    }

    return true;
}

// TODO: is_valid_chunk_name() does not respond with true on the result of chunk_name() because chunk_name() appends CHUNKS_FOLDER
// The naming should be changed to avoid confusion.

chunk_name :: (chunk: Chunk, ctx: Eval_Context) -> string {
    return sprint("%/%%", CHUNKS_FOLDER, chunk_hash(chunk, ctx), CHUNK_FILE_EXT);
}

chunk_unfinished_name :: (chunk: Chunk, ctx: Eval_Context) -> string {
    return sprint("%/%-unfinished%", CHUNKS_FOLDER, chunk_hash(chunk, ctx), CHUNK_FILE_EXT);
}

chunk_duration :: (using chunk: Chunk) -> Millis {
    return end - start;
}

chunk_rendered :: (chunk: Chunk, ctx: Eval_Context) -> bool {
    name := chunk_name(chunk, ctx);
    return file_exists(name);
}

Eval_Context :: struct {
    input_path: string;
    input_path_log:  [..]Token;
    output_path:    string;
    chat_log:       [..]Chat_Message_Group;
    chat_offset:    Millis;
    chats_loaded:   int;
    chunks:        [..]Chunk;
    chunks_defined_for_current_input: int;
    chapters:      [..]Chapter;
    cuts:          [..]Cut;

    args_stack:     [..]Token;
    chap_stack:     [..]Chapter;
    chap_offset:    Millis;

    video_codec:    Option(Token);
    video_bitrate:  Option(Token);
    audio_codec:    Option(Token);
    audio_bitrate:  Option(Token);

    extra_out_flags: [..]Token;
    extra_in_flags:  [..]Token;
}

ctx_contains_chunk_with_name :: (using ctx: *Eval_Context, file_path: string) -> bool {
    for chunk: chunks {
        if chunk_name(chunk, ctx) == file_path {
            return true;
        }
    }
    return false;
}

ctx_type_check_args :: (using ctx: *Eval_Context, loc: Source_Code_Location, signature: ..Token_Kind) -> (args: []Token, ok: bool) {
    args: [..]Token;

    if args_stack.count < signature.count {
        log_error("%: ERROR: Expected % arguments but got %", loc_string(loc), signature.count, args_stack.count);
        return .[], false;
    }

    for kind: signature {
        arg := pop(*args_stack);
        if kind != arg.kind {
            log_error("%: ERROR: Expected % but got %", loc_string(arg.loc), token_kind_name(kind), token_kind_name(arg.kind));
            return .[], false;
        }
        array_add(*args, arg);
    }

    return args, true;
}

ctx_default :: () -> (ctx: Eval_Context, ok: bool) {
    ctx := Eval_Context.{
        output_path = "output.mp4",
    };

    ok: bool;

    home:, ok = get_home_directory();
    if !ok return ctx, true;

    path := path_join(home, ".markut");
    if !file_exists(path) return ctx, true;

    content:, ok = read_entire_file(path);
    if !ok return ctx, false;
    if !ctx_eval_markut_content(*ctx, content, path) return ctx, false;

    return ctx, true;
}

max_chapters_loc_width_plus_one :: (chapters: []Chapter) -> int {
    loc_width := 0;
    for chapter: chapters {
        // TODO: loc_string() should include the extra ":", but that requires a huge refactoring in all the places where call it explicitly or implicitly
        loc_width = max(loc_width, loc_string(chapter.loc).count + 1);
    }
    return loc_width;
}

max_chunks_loc_width_plus_one :: (chunks: []Chunk) -> int {
    loc_width := 0;
    for chunk: chunks {
        // TODO: loc_string() should include the extra ":", but that requires a huge refactoring in all the places where call it explicitly or implicitly
        loc_width = max(loc_width, loc_string(chunk.loc).count + 1);
    }
    return loc_width;
}

max_tokens_loc_width_plus_one :: (tokens: []Token) -> int {
    loc_width := 0;
    for token: tokens {
        // TODO: loc_string() should include the extra ":", but that requires a huge refactoring in all the places where call it explicitly or implicitly
        loc_width = max(loc_width, loc_string(token.loc).count + 1);
    }
    return loc_width;
}

print_flags_summary :: (flags: []Token) {
    loc_width := max_tokens_loc_width_plus_one(flags);
    // TODO: merge together parameters defined on the same line
    for flag: flags {
        print("% %\n", pad_end(loc_width, join(loc_string(flag.loc), ":")), flag.text);
    }
}

ctx_print_summary :: (using ctx: Eval_Context) {
    print(">>> Main Output Parameters:\n");
    if video_codec.is_some {
        print("Video Codec:   % (Defined at %)\n", video_codec.unwrap.text, loc_string(video_codec.unwrap.loc));
    } else {
        print("Video Codec:   % (Default)\n", DEFAULT_VIDEO_CODEC);
    }
    if video_bitrate.is_some {
        print("Video Bitrate: % (Defined at %)\n", video_bitrate.unwrap.text, loc_string(video_bitrate.unwrap.loc));
    } else {
        print("Video Bitrate: % (Default)\n", DEFAULT_VIDEO_BITRATE);
    }
    if audio_codec.is_some {
        print("Audio Codec:   % (Defined at %)\n", audio_codec.unwrap.text, loc_string(audio_codec.unwrap.loc));
    } else {
        print("Audio Codec:   % (Default)\n", DEFAULT_AUDIO_CODEC);
    }
    if audio_bitrate.is_some {
        print("Audio Bitrate: % (Defined at %)\n", audio_bitrate.unwrap.text, loc_string(audio_bitrate.unwrap.loc));
    } else {
        print("Audio Bitrate: % (Default)\n", DEFAULT_AUDIO_BITRATE);
    }
    print("\n");
    if extra_in_flags.count > 0 {
        print(">>> Extra Input Parameters:\n");
        print_flags_summary(extra_in_flags);
        print("\n");
    }
    if extra_out_flags.count > 0 {
        print(">>> Extra Output Parameters:\n");
        print_flags_summary(extra_out_flags);
        print("\n");
    }
    print(">>> Twitch Chat Logs (Detected by regex `%`)\n", TWITCH_VOD_FILE_REGEXP_FOR_REPORTING);
    loc_width := max_tokens_loc_width_plus_one(input_path_log);
    for input_path: input_path_log {
        video_id := extract_video_id_from_twitch_vod_file_name(input_path.text);
        if video_id {
            print("% https://www.twitchchatdownloader.com/video/%\n", pad_end(loc_width, join(loc_string(input_path.loc), ":")), video_id);
        } else {
            print("% NO MATCH\n", pad_end(loc_width, join(loc_string(input_path.loc), ":")));
        }
    }
    print("\n");
    loc_width = max_chunks_loc_width_plus_one(chunks);
    print(">>> Cuts (%):\n", max(chunks.count-1, 0));
    full_length: Millis = 0;
    finished_length: Millis = 0;
    rendered_length: Millis = 0;
    for chunk, i: chunks {
        if i < chunks.count-1 {
            print("% Cut % - %\n", pad_end(loc_width, join(loc_string(chunk.loc), ":")), formatInt(i, minimum_digits=2, padding = " "[0]), millis_to_ts(full_length+chunk_duration(chunk)));
        }
        full_length += chunk_duration(chunk);
        if !chunk.unfinished {
            finished_length += chunk_duration(chunk);
        }
        
        if chunk_rendered(chunk, ctx) {
            rendered_length += chunk_duration(chunk);
        }
    }
    print("\n");
    print(">>> Chunks (%):\n", chunks.count);
    for chunk, index: chunks {
        rendered := chunk_rendered(chunk, ctx);
        check_mark := "[ ]";
        if rendered {
            check_mark = "[x]";
        }
        print("% % % Chunk % - % -> % (Duration: %)\n",
            pad_end(loc_width, join(loc_string(chunk.loc), ":")),
            check_mark,
            slice(chunk_hash(chunk, ctx), 0, CHUNK_HASH_ABBREV),
            formatInt(index, minimum_digits = 2, padding = " "[0]),
            millis_to_ts(chunk.start),
            millis_to_ts(chunk.end),
            millis_to_ts(chunk_duration(chunk)));
        // TODO: Print extra output flags of the chunk somehow (not sure if have enough space for that though);
    }
    print("\n");
    print(">>> YouTube Chapters (%):\n", chapters.count);
    loc_width = max_chapters_loc_width_plus_one(chapters);
    for chapter: chapters {
        print("% - % - %\n", pad_end(loc_width, join(loc_string(chapter.loc), ":")), millis_to_youtube_ts(chapter.timestamp), chapter.label);
    }
    print("\n");
    print(">>> Length:\n");
    print("Rendered Length: %\n", millis_to_ts(rendered_length));
    print("Finished Length: %\n", millis_to_ts(finished_length));
    print("Full Length:     %\n", millis_to_ts(full_length));
}

Func :: struct {
    description: string;
    signature:   string;
    category:    string;
    run:         (ctx: *Eval_Context, command: string, token: Token) -> bool;
}

funcs: Table(string, Func);

funcs_init :: () {
    table_add(*funcs, "home", {
        description = "Path to the home folder.",
        category    = "Misc",
        signature   = "-- <path:String>",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            home, ok := get_home_directory();
            if !ok {
                log_error("%: ERROR: could not get home folder", loc_string(token.loc));
                return false;
            }
            array_add(*args_stack, {
                kind = .STRING,
                text = home,
                loc  = token.loc,
            });
            return true;
        },
    });

    table_add(*funcs, "concat", {
        description = "Concatenate two strings.",
        category    = "Misc",
        signature   = "<a:String> <b:String> -- <a++b:String>",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING, .STRING);
            if !ok {
                log_error("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            array_add(*args_stack, {
                kind = .STRING,
                text = join(args[1].text, args[0].text),
                loc  = token.loc,
            });
            return true;
        },
    });

    table_add(*funcs, "include_if_exists", {
        description = "Try to include another MARKUT file but do not fail if it does not exist.",
        category =    "Misc",
        signature =   "<path:String> --",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                log_error("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            path := args[0];
            return ctx_eval_markut_file(ctx, *path.loc, path.text, true);
        },
    });

    table_add(*funcs, "video_bitrate", {
        description = sprint("Set the value of the output video bitrate flag (-vb). Default is \"%\".", DEFAULT_VIDEO_BITRATE),
        signature   = "<bitrate:String> --",
        category    = "FFmpeg Arguments",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                log_error("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            video_bitrate = Some(args[0]);
            return true;
        },
    });

    table_add(*funcs, "outf", {
        description = "Append extra output flag for every chunk",
        signature =   "<flag:String> --",
        category =    "FFmpeg Arguments",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                log_error("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            array_add(*extra_out_flags, args[0]);
            return true;
        },
    });

    table_add(*funcs, "input", {
        description = "Set the current input for the consequent chunks.",
        category    = "Misc",
        signature   = "<filePath:String> --",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            path := args[0];
            if path.text.count == 0 {
                print("%: ERROR: cannot set empty input path\n", loc_string(path.loc));
                return false;
            }
            input_path = path.text;
            array_add(*input_path_log, path);
            chunks_defined_for_current_input = 0;
            return true;
        },
    });

    table_add(*funcs, "dup", {
        description = "Duplicate the argument on top of the stack",
        signature =   "<a:Type1> -- <a:Type1> <a:Type1>",
        category =    "Stack",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            arity := 1;
            if args_stack.count < arity {
                print("%: Expected % arguments but got %", loc_string(token.loc), arity, args_stack.count);
                return false;
            }
            n := args_stack.count;
            // TODO: the location of the dupped value should be the location of the "dup" token
            array_add(*args_stack, args_stack[n-1]);
            return true;
        },
    });

    table_add(*funcs, "chapter", {
        description = "Define a new YouTube chapter for within a chunk for `markut summary` command.",
        category =    "Chapter",
        signature =   "<timestamp:Timestamp> <title:String> --",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING, .TIMESTAMP);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            array_add(*chap_stack, {
                loc       = args[1].loc,
                label     = args[0].text,
                timestamp = args[1].timestamp,
            });
            return true;
        },
    });

    table_add(*funcs, "chunk", {
        description = "Define a chunk$SPOILER$ between `start` and `end` timestamp for the current input defined by the `input` func",
        category    = "Chunk",
        signature   = "<start:Timestamp> <end:Timestamp> --",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .TIMESTAMP, .TIMESTAMP);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }

            start := args[1];
            end := args[0];

            if start.timestamp < 0 {
                print("%: ERROR: the start of the chunk is negative %\n", loc_string(start.loc), millis_to_ts(start.timestamp));
                return false;
            }

            if end.timestamp < 0 {
                print("%: ERROR: the end of the chunk is negative %\n", loc_string(end.loc), millis_to_ts(end.timestamp));
                return false;
            }

            if start.timestamp > end.timestamp {
                print("%: ERROR: the end of the chunk % is earlier than its start %\n", loc_string(end.loc), millis_to_ts(end.timestamp), millis_to_ts(start.timestamp));
                print("%: NOTE: the start is located here\n", loc_string(start.loc));
                return false;
            }

            chunk := Chunk.{
                loc        = token.loc,
                start      = start.timestamp,
                end        = end.timestamp,
                input_path = input_path,
            };
            array_add(*chunk.chat_log, ..slice_chat_log(chat_log, start.timestamp, end.timestamp));

            array_add(*chunks, chunk);

            for chapter: chap_stack {
                if chapter.timestamp < chunk.start || chunk.end < chapter.timestamp {
                    print("%: ERROR: the timestamp % of chapter \"%\" is outside of the the current chunk\n", loc_string(chapter.loc), millis_to_ts(chapter.timestamp), chapter.label);
                    print("%: NOTE: which starts at %\n", loc_string(start.loc), millis_to_ts(start.timestamp));
                    print("%: NOTE: and ends at %\n", loc_string(end.loc), millis_to_ts(end.timestamp));
                    return false;
                }

                array_add(*chapters, {
                    loc       = chapter.loc,
                    timestamp = chapter.timestamp - chunk.start + chap_offset,
                    label     = chapter.label,
                });
            }

            chap_offset += chunk.end - chunk.start;
            chap_stack.count = 0;
            chunks_defined_for_current_input += 1;
            return true;
        },
    });

    table_add(*funcs, "chat", {
        description = "Load a chat log file generated by https://www.twitchchatdownloader.com/$SPOILER$ which is going to be used by the subsequent `chunk` func calls to include certain messages into the subtitles generated by the `markut chat` subcommand. There could be only one loaded chat log at a time. Repeated calls to the `chat` func replace the currently loaded chat log with another one. The already defined chunks keep the copy of the logs that were loaded at the time of their definition.",
        signature   = "<path:String> --",
        category    = "Chat",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            path := args[0];
            loaded_chat_log:, ok = load_twitch_chat_downloader_csv_but_parse_manually(path.text);
            if !ok return false;
            chat_log.count = 0;
            array_add(*chat_log, ..loaded_chat_log);
            chat_offset = 0;
            chats_loaded += 1;
            return true;
        },
    });

    table_add(*funcs, "chat_pin", {
        description = "Pins the chat timestamp to the specific video timestamp$SPOILER$ for the currently loaded with the `chat` command chat log.",
        category    = "Chat",
        signature   = "<video:Timestamp> <chat:Timestamp> --",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            if ctx.chats_loaded == 0 {
                print("%: ERROR: chat pins should be applied after a `chat` command. Otherwise they are applied to nothing.\n", loc_string(token.loc));
                return false;
            }
            if ctx.chunks_defined_for_current_input > 0  {
                print("%: ERROR: chat pins should be applied before any `chunk` commands within a single `input`. This is due to `chunk` commands making copies of the chat slices that are not affected by the consequent chat pins\n", loc_string(token.loc));
                return false;
            }
            // TODO: it's important that chat offsets are applied in the sorted order and do not overlap.
            // Maybe the language should enforce that somehow.

            args, ok := ctx_type_check_args(ctx, token.loc, .TIMESTAMP, .TIMESTAMP);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }

            video := args[1];
            chat  := args[0];

            if video.timestamp < 0 {
                print("%: ERROR: the video timestamp of the chat pin is negative %\n", loc_string(video.loc), millis_to_ts(video.timestamp));
                return false;
            }

            if chat.timestamp < 0 {
                print("%: ERROR: the chat timestamp of the chat pin is negative %\n", loc_string(chat.loc), millis_to_ts(chat.timestamp));
                return false;
            }

            chat_len := ctx.chat_log.count;
            if chat_len > 0 {
                last_timestamp   := ctx.chat_log[chat_len-1].time_offset;
                video_timestamp  := video.timestamp;
                chat_timestamp   := chat.timestamp - ctx.chat_offset;
                // TODO: I'm not sure what's the best way to handle the case when `chat <= video`.
                // Do we just cut out the messages between `chat` and `video` or not?
                delta  := chat_timestamp - video_timestamp;
                before := slice_chat_log(ctx.chat_log, 0, video_timestamp);
                after  := slice_chat_log(ctx.chat_log, chat_timestamp, last_timestamp);
                for *after {
                    it.time_offset -= delta;
                }
                ctx.chat_offset += delta;
                ctx.chat_log.count = 0;
                array_add(*ctx.chat_log, ..before);
                array_add(*ctx.chat_log, ..after);
            }

            return true;
        },
    });

    table_add(*funcs, "no_chat", {
        description = "Clears out the current loaded chat log$SPOILER$ as if nothing is loaded",
        category =    "Chat",
        signature =   "--",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            chat_log.count = 0;
            chat_offset = 0;
            return true;
        },
    });

    table_add(*funcs, "cut", {
        description = "Equivalent to `<offset> cut_start <offset> cut_end`.",
        category    = "Misc",
        signature   = "<offset:Timestamp> --",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .TIMESTAMP);
            if !ok {
                log_error("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            offset := args[0];
            array_add(*cuts, {
                start_loc    = token.loc,
                start_offset = offset.timestamp,
                start_chunk  = chunks.count - 1,
                end_loc      = token.loc,
                end_offset   = offset.timestamp,
                end_chunk    = chunks.count,
                closed       = true,
            });
            return true;
        },
    });

    table_add(*funcs, "unfinished", {
        description = "Mark the last defined chunk as unfinished$SPOILER$. This is used by the `markut watch` subcommand. `markut watch` does not render any unfinished chunks and keeps monitoring the MARKUT file until there is no unfinished chunks.",
        signature   = "--",
        category    = "Chunk",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            if ctx.chunks.count == 0 {
                log_error("%: ERROR: no chunks defined for marking as unfinished\n", loc_string(token.loc));
                return false;
            }
            peek_pointer(ctx.chunks).unfinished = true;
            return true;
        },
    });

    table_add(*funcs, "blur", {
        description = "Blur the last defined chunk$SPOILER$. Useful for bluring out sensitive information.",
        signature   = "--",
        category    = "Chunk",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            if ctx.chunks.count == 0 {
                print("%: ERROR: no chunks defined for a blur\n", loc_string(token.loc));
                return false;
            }
            peek_pointer(ctx.chunks).blur = true;
            return true;
        },
    });

    table_add(*funcs, "drop_chapter", {
        description = "Remove the last defined chapter$SPOILER$. Useful for disabling a certain chapter, so you can reenable it later if needed.",
        signature   = "--",
        category    = "Chapter",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            if chap_stack.count > 0 {
                pop(*chap_stack);
                return true;
            }
            if chapters.count > 0 {
                pop(*chapters);
                return true;
            }
            print("%: ERROR: no chapters defined for removal\n", loc_string(token.loc));
            return false;
        },
    });

    table_add(*funcs, "drop_chunk", {
        description = "Remove the last defined chunk$SPOILER$. Useful for disabling a certain chunk, so you can reenable it later if needed.",
        signature   = "--",
        category    = "Chunk",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            if chunks.count <= 0 {
                print("%: ERROR: no chunks defined for removal\n", loc_string(token.loc));
                return false;
            }
            pop(*chunks);
            return true;
        },
    });

    table_add(*funcs, "video_codec", {
        description = sprint("Set the value of the output video codec flag (-c:v). Default is \"%\".", DEFAULT_VIDEO_CODEC),
        signature   = "<codec:String> --",
        category    = "FFmpeg Arguments",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            video_codec = Some(args[0]);
            return true;
        },
    });

    table_add(*funcs, "audio_codec", {
        description = sprint("Set the value of the output audio codec flag (-c:a). Default is \"%\".", DEFAULT_AUDIO_CODEC),
        signature =   "<codec:String> --",
        category =    "FFmpeg Arguments",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            audio_codec = Some(args[0]);
            return true;
        },
    });

    table_add(*funcs, "audio_bitrate", {
        description = sprint("Set the value of the output audio bitrate flag (-ab). Default is \"%\".", DEFAULT_AUDIO_BITRATE),
        signature   = "<bitrate:String> --",
        category    = "FFmpeg Arguments",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            audio_bitrate = Some(args[0]);
            return true;
        },
    });

    table_add(*funcs, "chunk_outf", {
        description = "Append extra output flag to the last defined chunk",
        signature =   "<flag:String> --",
        category =    "FFmpeg Arguments",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            if chunks.count == 0 {
                print("%: ERROR: no chunks defined to add extra output flag to\n", loc_string(token.loc));
                return false;
            }

            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }

            array_add(*peek_pointer(chunks).extra_out_flags, args[0]);

            return true;
        },
    });

    table_add(*funcs, "inf", {
        description = "Append extra input flag for every chunk",
        signature =   "<flag:String> --",
        category =    "FFmpeg Arguments",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            array_add(*extra_in_flags, args[0]);
            return true;
        },
    });

    table_add(*funcs, "over", {
        description = "Copy the argument below the top of the stack on top",
        signature =   "<a:Type1> <b:Type2> -- <a:Type1> <b:Type2> <a:Type1>",
        category =    "Stack",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            arity := 2;
            if args_stack.count < arity {
                print("%: Expected % arguments but got %", loc_string(token.loc), arity, args_stack.count);
                return false;
            }
            n := args_stack.count;
            array_add(*args_stack, args_stack[n-2]);
            return true;
        },
    });

    table_add(*funcs, "swap", {
        description = "Swap two argument on top of the stack",
        signature =   "<b:Type2> <a:Type1> -- <a:Type1> <b:Type2>",
        category =    "Stack",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            arity := 2;
            if args_stack.count < arity {
                print("%: Expected % arguments but got %", loc_string(token.loc), arity, args_stack.count);
                return false;
            }
            n := args_stack.count;
            args_stack[n-1], args_stack[n-2] = args_stack[n-2], args_stack[n-1];
            return true;
        },
    });

    table_add(*funcs, "drop", {
        description = "Drop the argument on top of the stack",
        signature =   "<a:Type1> --",
        category =    "Stack",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            arity := 1;
            if args_stack.count < arity {
                print("%: Expected % arguments but got %", loc_string(token.loc), arity, args_stack.count);
                return false;
            }
            n := args_stack.count;
            pop(*args_stack);
            return true;
        },
    });

    table_add(*funcs, "cut_end", {
        description = "Define cut end for `markut cut` command.",
        category =    "Misc",
        signature =   "<end:Timestamp> --",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .TIMESTAMP);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            offset := args[0];

            if cuts.count == 0 {
                print("%: ERROR: no cuts to close\n", loc_string(token.loc));
                return false;
            }

            previous_cut := peek_pointer(cuts);
            if previous_cut.closed {
                print("%: ERROR: no cuts to close\n", loc_string(token.loc));
                print("%: NOTE: previous cut was closed here\n", previous_cut.end_loc);
                return false;
            }

            previous_cut.closed = true;
            previous_cut.end_loc = token.loc;
            previous_cut.end_chunk = chunks.count;
            previous_cut.end_offset = offset.timestamp;

            return true;
        },
    });

    table_add(*funcs, "cut_start", {
        description = "Define cut start for `markut cut` command.",
        category =    "Misc",
        signature =   "<start:Timestamp> --",
        run = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .TIMESTAMP);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            offset := args[0];

            if cuts.count > 0 {
                previous_cut := peek_pointer(cuts);
                if !previous_cut.closed {
                    print("%: ERROR: you are starting a new cut before closing the previous one", loc_string(token.loc));
                    print("%: NOTE: the previous cut is started here", previous_cut.start_loc);
                    return false;
                }
            }

            array_add(*cuts, .{
                start_loc    = token.loc,
                start_chunk  = chunks.count - 1,
                start_offset = offset.timestamp,
            });
            return true;
        },
    });

    table_add(*funcs, "include", {
        description = "Include another MARKUT file and fail if it does not exist.",
        category    = "Misc",
        signature   = "<path:String> --",
        run         = (using ctx: *Eval_Context, command: string, token: Token) -> bool {
            args, ok := ctx_type_check_args(ctx, token.loc, .STRING);
            if !ok {
                print("%: ERROR: type check failed for %\n", loc_string(token.loc), command);
                return false;
            }
            path := args[0];
            return ctx_eval_markut_file(ctx, *path.loc, path.text, false);
        },
    });
}

ctx_eval_markut_content :: (using ctx: *Eval_Context, content: string, file_path_for_location_reporting: string) -> bool {
    lexer := new_lexer(content, file_path_for_location_reporting);
    token: Token;
    ok: bool;
    while true {
        token, ok = lexer_next(*lexer);
        if !ok return false;

        if token.kind == .EOF break;

        args: []Token;
        if token.kind == {
        case .DASH;
            args, ok = ctx_type_check_args(ctx, token.loc, .TIMESTAMP, .TIMESTAMP);
            if !ok {
                log_error("%: ERROR: type check failed for subtraction\n", loc_string(token.loc));
                return false;
            }
            array_add(*args_stack, {
                loc       = token.loc,
                kind      = .TIMESTAMP,
                timestamp = args[1].timestamp - args[0].timestamp,
            });
        case .PLUS;
            args, ok = ctx_type_check_args(ctx, token.loc, .TIMESTAMP, .TIMESTAMP);
            if !ok {
                log_error("%: ERROR: type check failed for addition\n", loc_string(token.loc));
                return false;
            }
            array_add(*args_stack, {
                loc       =  token.loc,
                kind      = .TIMESTAMP,
                timestamp = args[1].timestamp + args[0].timestamp,
            });
        case .STRING;
            #through;
        case .TIMESTAMP;
            array_add(*args_stack, token);
        case .SYMBOL;
            command := token.text;
            f := table_find_pointer(*funcs, command);
            if !f {
                log_error("%: ERROR: Unknown command %", loc_string(token.loc), command);
                return false;
            }
            if !f.run(ctx, command, token) return false;
        case;
            log_error("%: ERROR: Unexpected token %\n", loc_string(token.loc), token_kind_name(token.kind));
            return false;
        }
    }

    return true;
}

ctx_eval_markut_file :: (ctx: *Eval_Context, loc: *Source_Code_Location, path: string, ignore_if_missing: bool) -> bool {
    content, ok := read_entire_file(path);

    if !ok {
        sb: String_Builder;
        if loc {
            print_to_builder(*sb, "%: ", loc_string(loc));
        }
        if ignore_if_missing {
            append(*sb, "WARNING: ");
        } else {
            append(*sb, "ERROR: ");
        }
        print_to_builder(*sb, "could not read file \"%\"", path);
        log_error("%", builder_to_string(*sb));
        return ignore_if_missing;
    }

    return ctx_eval_markut_content(ctx, content, path);
}

ctx_finish_eval :: (using ctx: *Eval_Context) -> bool {
    ok := true;
    for i: 0..chapters.count-2 {
        duration := chapters[i+1].timestamp - chapters[i].timestamp;
        // TASK(20260910-115009): Angled brackets are not allowed on You_Tube. Let's make `markut-chapters` check for that.
        if duration < MIN_YOUTUBE_CHAPTER_DURATION {
            print("%: ERROR: the chapter \"%\" has duration % which is shorter than the minimal allowed YouTube chapter duration which is % (See https://support.google.com/youtube/answer/9884579)\n", loc_string(chapters[i].loc), chapters[i].label, millis_to_ts(duration), millis_to_ts(MIN_YOUTUBE_CHAPTER_DURATION));
            print("%: NOTE: the chapter ends here\n", loc_string(chapters[i+1].loc));
            ok = false;
        }
    }

    if chapters.count > 0 {
        first := chapters[0];
        if first.timestamp > 0 {
            print("%: ERROR: first chapter must start at 0:00:00 of the output video. But this one starts at % (See https://support.google.com/youtube/answer/9884579)\n", loc_string(first.loc), millis_to_ts(first.timestamp));
            ok = false;
        }
    }

    if args_stack || chap_stack {
        for arg: args_stack {
            print("%: ERROR: unused argument\n", loc_string(arg.loc));
        }
        for chap: chap_stack {
            print("%: ERROR: unused chapter\n", loc_string(chap.loc));
        }
        ok = false;
    }

    for cut: cuts {
        if !cut.closed {
            print("%: ERROR: unclosed cut\n", loc_string(cut.start_loc));
            ok = false;
        }
    }

    return ok;
}

Chapter :: struct {
    loc: Source_Code_Location;
    timestamp: Millis;
    label:     string;
}

Cut :: struct {
    start_loc:    Source_Code_Location;
    start_offset: Millis;
    start_chunk:  int;
    end_loc:      Source_Code_Location;
    end_offset:   Millis;
    end_chunk:    int;
    closed:       bool;
}

ffmpeg_args_to_cut_chunk :: (using ctx: Eval_Context, chunk: Chunk) -> (args: []string) {
    args: [..]string;
    array_add(*args, "-ss", millis_to_secs_for_ffmpeg(chunk.start));
    for in_flag: extra_in_flags {
        array_add(*args, in_flag.text);
    }
    array_add(*args, "-i", chunk.input_path);

    if video_codec.is_some {
        array_add(*args, "-c:v", video_codec.unwrap.text);
    } else {
        array_add(*args, "-c:v", DEFAULT_VIDEO_CODEC);
    }
    if video_bitrate.is_some {
        array_add(*args, "-vb", video_bitrate.unwrap.text);
    } else {
        array_add(*args, "-vb", DEFAULT_VIDEO_BITRATE);
    }
    if audio_codec.is_some {
        array_add(*args, "-c:a", audio_codec.unwrap.text);
    } else {
        array_add(*args, "-c:a", DEFAULT_AUDIO_CODEC);
    }
    if audio_bitrate.is_some {
        array_add(*args, "-ab", audio_bitrate.unwrap.text);
    } else {
        array_add(*args, "-ab", DEFAULT_AUDIO_BITRATE);
    }
    array_add(*args, "-t", millis_to_secs_for_ffmpeg(chunk_duration(chunk)));
    if chunk.blur {
        array_add(*args, "-vf", "boxblur=50:5");
    }
    for out_flag: extra_out_flags {
        array_add(*args, out_flag.text);
    }
    for out_flag: chunk.extra_out_flags {
        array_add(*args, out_flag.text);
    }
    return args;
}

#run {
    chunk: Chunk;
    ctx: Eval_Context;
    args := ffmpeg_args_to_cut_chunk(ctx, chunk);
    assert(array_equals(args, ["-ss", "0.000", "-i", "", "-c:v", "libx264", "-vb", "4000k", "-c:a", "aac", "-ab", "300k", "-t", "0.000"]));
}

ffmpeg_path_to_bin :: () -> (ffmpeg_path: string) {
    ffmpeg_path := "ffmpeg";
    // TASK(20260910-115027): Replace `FFMPEG_PREFIX` envar in favor of a func `ffmpeg_prefix` that you have to call in `$HOME/.markut`
    ffmpeg_prefix := getenv("FFMPEG_PREFIX");
    if ffmpeg_prefix {
        ffmpeg_path = path_join(to_string(ffmpeg_prefix), "bin", "ffmpeg");
    }
    return ffmpeg_path;
}

#run {
    setenv("FFMPEG_PREFIX", "/path/to/ffmpeg/", 1);
    assert(ffmpeg_path_to_bin() == "/path/to/ffmpeg/bin/ffmpeg");
}

log_cmd :: (args: ..string) {
    chunks: [..]string;
    for arg: args {
        if contains(arg, " ") {
            // TASK(20260910-115048): use proper shell escaping in logCmd instead of just wrapping with double quotes
            array_add(*chunks, join("\"", arg, "\""));
        } else {
            array_add(*chunks, arg);
        }
    }
    log("[CMD] %\n", join(..chunks, separator=" "));
}

ffmpeg_cut_chunk :: (ctx: Eval_Context, chunk: Chunk) -> (ok: bool) {
    if chunk_rendered(chunk, ctx) {
        log("INFO: % is already rendered\n", chunk_name(chunk, ctx));
        return false;
    }

    make_directory_if_it_does_not_exist(CHUNKS_FOLDER, recursive = true);

    ffmpeg := ffmpeg_path_to_bin();
    args: [..]string;
    array_add(*args, ffmpeg);

    // We always rerender unfinished chunk file, because it might still
    // exist due to the rendering erroring out or canceling. It's a
    // temporary file that is copied and renamed in the chunks/ folder
    // after the rendering has finished successfully. The successfully
    // rendered chunks are not being rerendered due to the check at
    // the beginning of the function.
    array_add(*args, "-y");
    array_add(*args, ..ffmpeg_args_to_cut_chunk(ctx, chunk));
    unfinished_chunk_name := chunk_unfinished_name(chunk, ctx);
    array_add(*args, unfinished_chunk_name);

    log_cmd(..args);
    result := Process.run_command(..args);
    if result.exit_code != 0 {
        log_error("ERROR: failed to cut chunk %", chunk_name(chunk, ctx));
        return false;
    }

    log("INFO: Rename % -> %\n", unfinished_chunk_name, chunk_name(chunk, ctx));
    return atomic_file_replace_or_just_rename_if_destination_file_does_not_exist(unfinished_chunk_name, chunk_name(chunk, ctx), log_errors = true);
}

ffmpeg_concat_chunks :: (list_path: string, output_path: string) -> (ok: bool) {
    ffmpeg := ffmpeg_path_to_bin();
    args: [..]string;
    array_add(*args, ffmpeg);

    // Unlike ffmpeg_Cut_Chunk(), concatinating chunks is really
    // cheap. So we can just allow ourselves to always do that no
    // matter what.
    array_add(*args, "-y");

    array_add(*args, "-f", "concat");
    array_add(*args, "-safe", "0");
    array_add(*args, "-i", list_path);
    array_add(*args, "-c", "copy");
    array_add(*args, output_path);

    log_cmd(..args);
    result := Process.run_command(..args);
    if result.exit_code != 0 {
        log_error("ERROR: failed to concat chunks");
        return false;
    }
    return true;
}

ffmpeg_fixup_input :: (input_path: string, output_path: string, y: bool) -> bool {
    ffmpeg := ffmpeg_path_to_bin();
    args: [..]string;
    array_add(*args, ffmpeg);

    if y then array_add(*args, "-y");

    // ffmpeg -y -i {{ morning_input }} -codec copy -bsf:v h264_mp4toannexb {{ morning_input }}.fixed.ts
    array_add(*args, "-i", input_path);
    array_add(*args, "-codec", "copy");
    array_add(*args, "-bsf:v", "h264_mp4toannexb");
    array_add(*args, output_path);
    log_cmd(..args);
    result := Process.run_command(..args);
    if result.exit_code != 0 {
        log_error("ERROR: failed to fixup the input file");
        return false;
    }
    return true;
}

ffmpeg_generate_concat_list :: (ctx: Eval_Context, chunks: []Chunk, output_path: string) -> (ok: bool) {
    sb: String_Builder;

    for chunk: chunks {
        print_to_builder(*sb, "file '%'\n", chunk_name(chunk, ctx));
    }

    ok := write_entire_file(output_path, builder_to_string(*sb));
    if !ok return false;
    log("INFO: Generated \"%\"", output_path);
    return true;
}

// This function is compatible with the format https://www.twitchchatdownloader.com/ generates.
// It does not use encoding/csv because that website somehow generates unparsable garbage.
load_twitch_chat_downloader_csv_but_parse_manually :: (path: string) -> (chat_log: []Chat_Message_Group, ok: bool) {
    chat_log: [..]Chat_Message_Group;
    content, ok := read_entire_file(path);
    if !ok return chat_log, false;

    for line, i: split(content, "\n") {
        if i == 0 && line == TWITCH_CHAT_DOWNLOADER_CSV_HEADER {
            // If first line contains the TwitchChatDownloader's stupid header, just ignore it. Just let people have it.
            continue;
        }
        if line.count == 0 {
            // We encounter empty line usually at the end of the file. So it should be safe to break.
            break;
        }

        _, left, right := split_from_left(line, ",");
        secs, success := to_integer(left);
        if !success {
            log_error("%:%: invalid timestamp", path, i);
            return chat_log, false;
        }

        _, left, right = split_from_left(right, ",");
        nickname := left;

        _, left, right = split_from_left(right, ",");
        color := left;
        text  := right;

        if text.count >= 2 && text[0] == "\"" && text[text.count-1] == "\"" {
            text = slice(text, 1, text.count-2);
        }

        messages: [..]Chat_Message;
        array_add(*messages, .{color = color, nickname = nickname, text = text});
        array_add(*chat_log, .{
            time_offset = (secs * 1000).(Millis),
            messages = messages,
        });
    }

    merge_sort(chat_log, (a: Chat_Message_Group, b: Chat_Message_Group) -> int {
        return a.time_offset.(int) - b.time_offset.(int);
    });

    return compress_chat_log(chat_log), true;
}

// IMPORTANT! chat_log is assumed to be sorted by time_offset.
slice_chat_log :: (chat_log: []Chat_Message_Group, start: Millis, end: Millis) -> []Chat_Message_Group {
    // TASK(20260910-114950): Use Binary Search in slice_Chat_Log for a speed up on big chat logs when the performance becomes a problem
    lower := 0;
    while lower < chat_log.count && chat_log[lower].time_offset < start {
        lower += 1;
    }
    upper := lower;
    while upper < chat_log.count && chat_log[upper].time_offset <= end {
        upper += 1;
    }
    if lower < chat_log.count {
        return array_view(chat_log, lower, upper - lower);
    }
    return .[];
}

// IMPORTANT! chat_log is assumed to be sorted by time_offset.
// Groups messages with equal timestamps
compress_chat_log :: (chat_log: []Chat_Message_Group) -> []Chat_Message_Group {
    result: [..]Chat_Message_Group;
    for group: chat_log {
        if result.count > 0 && peek(result).time_offset == group.time_offset {
            array_add(*peek_pointer(result).messages, ..group.messages);
        } else {
            array_add(*result, group);
        }
    }
    return result;
}

#run {
    file_path :: "./tests/twitch-2846972015.csv";
    chat_log, ok := load_twitch_chat_downloader_csv_but_parse_manually(file_path);
    assert(ok);
    ytt_messages: [..]Ytt_Chat_Message;
    for group: chat_log {
        for message: group.messages {
            array_add(*ytt_messages, {
                time = group.time_offset,
                user = {
                    name = message.nickname,
                    color = parse_hex_color(message.color),
                },
                message = message.text,
            });
        }
    }
    batches := generate_batches(ytt_messages);
    xml := generate_xml(batches);
    chat_ytt: string;
    chat_ytt, ok = read_entire_file("./tests/chat-test.ytt");
    assert(ok);
    assert(chat_ytt == xml);
}

Subcommand :: struct {
    run: (name: string, args: []string) -> bool;
    description: string;
}

subcommands: Table(string, Subcommand);

subcommands_init :: () {
    table_add(*subcommands, "fixup", {
        description = "Fixup the initial footage",
        run = (name: string, args: []string) -> bool {
            Params :: struct {
                input: string; @"?Path to the input video file (mandatory)"
                output: string = "input.ts"; @"?Path to the output video file"
                y: bool = false; @"?Pass -y to ffmpeg"
            }
            success, params := parse_arguments(Params, args = args);
            if !success return false;

            if params.input == "" {
                show_help(Params, Default_Argument_Flags, help_triggers = []);
                log_error("ERROR: No -input file is provided\n");
                return false;
            }

            if !ffmpeg_fixup_input(params.input, params.output, params.y) return false;
            log("INFO, Generated %\n", params.output);

            return true;
        },
    });

    table_add(*subcommands, "cut", {
        description = "Render all cuts of the final video",
        run = (name: string, args: []string) -> bool {
            Params :: struct {
                markut := "MARKUT"; @"?Path to the MARKUT file";
                // TASK(20261206-232539): Unhardcode the video player
                open_last := false; @"?Open last cut in a video player (hardcoded to mpv for now)";
            }

            success, params := parse_arguments(Params, args = args);
            if !success return false;

            ctx, ok := ctx_default();
            if !ok return false;
            if !ctx_eval_markut_file(*ctx, null, params.markut, false) return false;
            if !ctx_finish_eval(*ctx) return false;

            if ctx.chunks.count == 0 {
                log_error("ERROR: No chunks defined. Nothing could be rendered I guess.\n");
                return false;
            }

            for cut, i: ctx.cuts {
                start_chunk  := cut.start_chunk;
                start_offset := cut.start_offset;
                if start_chunk < 0 {
                    start_chunk = 0;
                    start_offset = chunk_duration(ctx.chunks[start_chunk]);
                }
                if start_offset > chunk_duration(ctx.chunks[start_chunk]) {
                    log_error("%: TASK(20260910-115135): overflowing start offset is not implemented yet\n", loc_string(cut.start_loc));
                    return false;
                }
                end_chunk  := cut.end_chunk;
                end_offset := cut.end_offset;
                if end_chunk >= ctx.chunks.count {
                    end_chunk := ctx.chunks.count-1;
                    end_offset = chunk_duration(ctx.chunks[end_chunk]);
                }
                if end_offset > chunk_duration(ctx.chunks[end_chunk]) {
                    log_error("%: TASK(20260910-115139): overflowing end offset is not implemented yet\n", loc_string(cut.end_loc));
                    return false;
                }
                if start_chunk >= end_chunk {
                    log_error("%: TASK(20260910-115143): we don't handle overlapping start and end chunks\n", loc_string(cut.end_loc));
                    log_error("%: NOTE: start is here\n", loc_string(cut.start_loc));
                    return false;
                    // I think this may happen like this
                    // ```markut
                    // 5 cut_start
                    // 69 420 chunk
                    // 5 cut_end
                    // ```
                }
                cut_chunks: [..]Chunk;
                array_add(*cut_chunks, {
                    start      = ctx.chunks[start_chunk].end - start_offset,
                    end        = ctx.chunks[start_chunk].end,
                    input_path = ctx.chunks[start_chunk].input_path,
                    // TODO: this should probably copy the rest of the properties of the original chunk
                });
                for chunk: start_chunk+1..end_chunk-1 {
                    array_add(*cut_chunks, ctx.chunks[chunk]);
                }
                array_add(*cut_chunks, {
                    start      = ctx.chunks[end_chunk].start,
                    end        = ctx.chunks[end_chunk].start + end_offset,
                    input_path = ctx.chunks[end_chunk].input_path,
                    // TODO: this should probably copy the rest of the properties of the original chunk
                });

                for chunk: cut_chunks {
                    if !ffmpeg_cut_chunk(ctx, chunk) {
                        log_error("WARNING: Failed to cut chunk %", chunk_name(chunk, ctx));
                    }
                }

                list_path := sprint("cut-%-list.txt", formatInt(i, minimum_digits = 2));
                if !ffmpeg_generate_concat_list(ctx, cut_chunks, list_path) {
                    log_error("ERROR: Could not generate not generate concat list %\n", list_path);
                    return false;
                }

                cut_output_path := sprint("cut-%.mp4", formatInt(i, minimum_digits=2));
                if !ffmpeg_concat_chunks(list_path, cut_output_path) {
                    log_error("ERROR: Could not generate output file %\n", cut_output_path);
                    return false;
                }

                log_error("Generated %\n", cut_output_path);
                log_error("%: NOTE: cut is defined in here\n", loc_string(ctx.cuts[i].end_loc));
            }

            if params.open_last {
                if !ctx.cuts {
                    log_error("ERROR: no cuts are defined to open in the video player");
                    return false;
                }
                cut_output_path := sprint("cut-%.mp4", formatInt(ctx.cuts.count-1, minimum_digits=2));
                cmd := string.["mpv", cut_output_path];
                result := Process.run_command(..cmd);
                if result.exit_code != 0 {
                    log_error("ERROR: could not run video player with command: %", cmd);
                    return false;
                }
            }

            return true;
        },
    });

    table_add(*subcommands, "chunk", {
        description = "Render specific chunk of the final video",
        run = (name: string, args: []string) -> bool {
            Params :: struct {
                markut := "MARKUT"; @"?Path to the MARKUT file";
                // TODO: refer to a chunk by it's hash
                chunk := 0; @"?Chunk number to render";
            }
            success, params := parse_arguments(Params, args = args);
            if !success return false;

            ctx, ok := ctx_default();
            if !ok return false;
            if !ctx_eval_markut_file(*ctx, null, params.markut, false) return false;
            if !ctx_finish_eval(*ctx) return false;

            if params.chunk > ctx.chunks.count {
                log_error("ERROR: % is an incorrect chunk number. There is only % of them.\n", params.chunk, ctx.chunks.count);
                return false;
            }

            chunk := ctx.chunks[params.chunk];

            if ffmpeg_cut_chunk(ctx, chunk) return false;

            return true;
        },
    });

    table_add(*subcommands, "final", {
        description = "Render the final video",
        run = (name: string, args: []string) -> bool {
            Params :: struct {
                markut := "MARKUT"; @"?Path to the MARKUT file";
            }

            success, params := parse_arguments(Params, args = args);
            if !success return false;

            ctx, ok := ctx_default();
            if !ok return false;
            if !ctx_eval_markut_file(*ctx, null, params.markut, false) return false;
            if !ctx_finish_eval(*ctx) return false;

            for chunk: ctx.chunks {
                // We are ignoring the failure cutting the chunk for some reason.
                // (I don't remember why - rexim)
                _ := ffmpeg_cut_chunk(ctx, chunk);
            }

            list_path :: "final-list.txt";
            if !ffmpeg_generate_concat_list(ctx, ctx.chunks, list_path) return false;
            if !ffmpeg_concat_chunks(list_path, ctx.output_path) return false;
            ctx_print_summary(ctx);

            return true;
        },
    });

    table_add(*subcommands, "summary", {
        description = "Print the summary of the video",
        run = (name: string, args: []string) -> bool {
            Params :: struct {
                markut := "MARKUT"; @"?Path to the MARKUT file";
            }

            success, params := parse_arguments(Params, args = args);
            if !success return false;

            ctx, ok := ctx_default();
            if !ok return false;
            if !ctx_eval_markut_file(*ctx, null, params.markut, false) return false;
            if !ctx_finish_eval(*ctx) return false;

            ctx_print_summary(ctx);

            return true;
        },
    });

    table_add(*subcommands, "chat", {
        description = "Generate chat captions",
        run = (name: string, args: []string) -> bool {
            Params :: struct {
                markut := "MARKUT"; @"?Path to the MARKUT file";
                csv := false; @"?Generate the chat in the stupid Twich Chat Downloader CSV format. You can then feed this output to tools like SubChat https://github.com/Kam1k4dze/SubChat";
                ytt := false; @"?Generate the chat in ytt format using the SubChat's algorithm: https://github.com/Kam1k4dze/SubChat";
            }

            success, params := parse_arguments(Params, args = args);
            if !success return false;

            // It's kinda stupid, but I also want to kinda preserve backward compatibility with my reflexes - rexim
            if params.csv && params.ytt {
                log_error("ERROR: -csv and -ytt cannot be enabled simultaneously\n");
                return false;
            }

            ctx, ok := ctx_default();
            if !ok return false;
            if !ctx_eval_markut_file(*ctx, null, params.markut, false) return false;
            if !ctx_finish_eval(*ctx) return false;

            if params.csv {
                print("%\n", TWITCH_CHAT_DOWNLOADER_CSV_HEADER);
                cursor: Millis = 0;
                for chunk: ctx.chunks {
                    for message_group: chunk.chat_log {
                        timestamp := cursor + message_group.time_offset - chunk.start;
                        for message: message_group.messages {
                            print("%,%,%,\"%\"\n", timestamp, message.nickname, message.color, message.text);
                        }
                    }
                    cursor += chunk.end - chunk.start;
                }
            } else if params.ytt {
                chat: [..]Ytt_Chat_Message;
                cursor: Millis = 0;
                for chunk: ctx.chunks {
                    for message_group: chunk.chat_log {
                        timestamp := cursor + message_group.time_offset - chunk.start;
                        for message: message_group.messages {
                            array_add(*chat, .{
                                time = timestamp,
                                user = .{
                                    name = message.nickname,
                                    color = parse_hex_color(message.color),
                                },
                                message = message.text,
                            });
                        }
                    }
                    cursor += chunk.end - chunk.start;
                }

                params: Chat_Params;
                xml := generate_xml(generate_batches(chat, params), params);
                output_path := "chat.ytt";
                if !write_entire_file(output_path, xml) return false;
                print("Generated %\n", output_path);
            } else {
                ring: Ring(Chat_Message_Group);
                ring_reset_to_capacity(*ring, 1);
                time_cursor: Millis = 0;
                sub_rip_counter := 0;
                sb: String_Builder;
                for chunk: ctx.chunks {
                    prev_time := chunk.start;
                    for message: chunk.chat_log {
                        delta_time := message.time_offset - prev_time;
                        prev_time = message.time_offset;
                        if ring.count > 0 {
                            sub_rip_counter += 1;
                            print("%\n", sub_rip_counter);
                            print("% --> %\n", millis_to_subrip_ts(time_cursor), millis_to_subrip_ts(time_cursor+delta_time));
                            for ring_message_group: ring {
                                for message: ring_message_group.messages {
                                    print_to_builder(*sb, "[%] %\n", message.nickname, message.text);
                                }
                                print("%", builder_to_string(*sb));
                            }
                            print("\n");
                        }
                        time_cursor += delta_time;
                        ring_add(*ring, message);
                    }
                    time_cursor += chunk.end - prev_time;
                }
            }

            return true;
        },
    });

    table_add(*subcommands, "prune", {
        description = "Prune unused chunks",
        run = (name: string, args: []string) -> bool {
            Params :: struct {
                markut := "MARKUT"; @"?Path to the MARKUT file"
                f := false; @"?Force remove even the files that are not valid chunk. May remove unfinished chunks that are being rendered. Use with caution!"
            }

            success, params := parse_arguments(Params, args = args);
            if !success return false;

            ctx, ok := ctx_default();
            if !ok return false;
            if !ctx_eval_markut_file(*ctx, null, params.markut, false) return false;
            if !ctx_finish_eval(*ctx) return false;

            files := file_list(CHUNKS_FOLDER);

            for file_path: files {
                if !is_directory(file_path) {
                    file_name := path_filename(file_path);
                    if is_valid_chunk_name(file_name) || params.f {
                        if !ctx_contains_chunk_with_name(*ctx, file_path) {
                            log("INFO: deleting chunk file %\n", file_path);
                            if !file_delete(file_path) return false;
                        }
                    }
                }
            }

            log("INFO: DONE\n");

            return true;
        },
    });

    // TODO: Maybe watch mode should just be a flag for the `final` subcommand
    table_add(*subcommands, "watch", {
        description = "Render finished chunks in watch mode every time MARKUT file is modified",
        run = (name: string, args: []string) -> bool {
            Params :: struct {
                markut := "MARKUT"; @"?Path to the MARKUT file";
                skipcat := false; @"?Skip concatenation step";
            }

            success, params := parse_arguments(Params, args = args);
            if !success return false;

            log("INFO: Waiting for updates to %\n", params.markut);
            while true {
                reset_temporary_storage();
                push_allocator(temp);

                // NOTE: always use rsync(1) for updating the MARKUT file remotely.
                // This kind of crappy modification checking needs at least some sort of atomicity.
                // rsync(1) is as atomic as rename(2). So it's alright for majority of the cases.

                ctx, ok := ctx_default();
                if !ctx_eval_markut_file(*ctx, null, params.markut, false) return false;
                if !ctx_finish_eval(*ctx) return false;

                done := true;
                for chunk: ctx.chunks {
                    if chunk.unfinished {
                        done = false;
                        continue;
                    }

                    if !file_exists(chunk_name(chunk, ctx)) {
                        if !ffmpeg_cut_chunk(ctx, chunk) return false;
                        log("INFO: Waiting for more updates to %\n", params.markut);
                        done = false;
                        break;
                    }
                }

                if done break;

                sleep_milliseconds(1000);
            }

            ctx, ok := ctx_default();
            if !ok return false;
            if !ctx_eval_markut_file(*ctx, null, params.markut, false) return false;
            if !ctx_finish_eval(*ctx) return false;

            if !params.skipcat {
                list_path := "final-list.txt";
                if !ffmpeg_generate_concat_list(ctx, ctx.chunks, list_path) return false;
                if !ffmpeg_concat_chunks(list_path, ctx.output_path) return false;
            }

            ctx_print_summary(ctx);

            return true;
        },
    });

    table_add(*subcommands, "funcs", {
        description = "Print info about all the available funcs of the Markut Language",
        run = (command_name: string, args: []string) -> bool {
            if args.count > 0 {
                name := args[0];
                func := table_find_pointer(*funcs, name);
                if !func {
                    log_error("ERROR: no func named % is found\n", name);
                    return false;
                }
                print("% : %\n", name, func.signature);
                print("    %\n", join(..split(func.description, "$SPOILER$")));
                return true;
            }

            names: [..]string;
            for _, name: funcs {
                array_add(*names, name);
            }
            intro_sort(names, compare_strings);

            // Rare moment in my boring dev life when I actually need
            // a stable sort
            merge_sort(names, (a: string, b: string) -> int {
                return compare_strings(table_find_pointer(*funcs, a).category, table_find_pointer(*funcs, b).category);
            });

            if names.count > 0 {
                category := "";
                for name: names {
                    func := table_find_pointer(*funcs, name);
                    if category != func.category {
                        category = func.category;
                        print("%:\n", category);
                    }
                    print("    % - %\n", name, split(func.description, "$SPOILER$")[0]);
                }
            }
            return true;
        },
    });

    // TODO: twitch-chat-download is slower in Jai version than in Go
    table_add(*subcommands, "twitch-chat-download", {
        description = "Download Twitch Chat of a VOD and print it in the stupid format https://twitchchatdownloader.com/ uses to maintain compatibility with our existing chat parser",
        run = (command_name: string, args: []string) -> bool {
            Params :: struct {
                videoID: string; @"?Video ID of the Twitch VOD to download";
            }

            success, params := parse_arguments(Params, args = args);
            if !success return false;

            if params.videoID == "" {
                show_help(Params, Default_Argument_Flags, help_triggers = []);
                log_error("ERROR: No -videoID is provided\n");
                return false;
            }

            size_t :: u64;
            write_callback :: (ptr: *u8, size: size_t, nmemb: size_t, userdata: *void) -> size_t #c_call {
                builder := cast(*String_Builder)userdata;

                push_context {
                    append(builder, ptr, xx nmemb);
                }
                
                return nmemb;
            }

            curl := curl_easy_init();
            assert(curl != null);
            defer curl_easy_cleanup(curl);

            builder: String_Builder;
            defer free_buffers(*builder);

            request :: (curl: *CURL, builder: *String_Builder, url: string, data: string = "", method: string = "", headers: [] string = .[], include_headers: bool = false) -> response_body: string, response_code: int, curl_code: CURLcode {

                curl_easy_setopt(curl, .URL, temp_c_string(url));

                if method                              curl_easy_setopt(curl, .CUSTOMREQUEST, temp_c_string(method));
                if data || (method && method != "GET") curl_easy_setopt(curl, .POSTFIELDS, temp_c_string(data));
                if include_headers                     curl_easy_setopt(curl, .HEADER, 1); // simply prepends headers to body
                if method == "HEAD"                    curl_easy_setopt(curl, .NOBODY, 1);

                if headers.count {
                    slist: *curl_slist;
                    // TODO: Doesn't curl slist need to be deallocated explicitly?
                    for headers  slist = curl_slist_append(slist, temp_c_string(it));
                    curl_easy_setopt(curl, .HTTPHEADER, slist);
                }

                curl_easy_setopt(curl, .WRITEFUNCTION, write_callback);
                curl_easy_setopt(curl, .WRITEDATA,     builder);

                // actually execute the request. this is blocking
                curl_code: CURLcode = curl_easy_perform(curl);

                response_code: int;
                if curl_code == .OK  curl_easy_getinfo(curl, .RESPONSE_CODE, *response_code);

                response_body: string = builder_to_string(builder);

                return response_body, response_code, curl_code;
            }

            query_messages_by_offset :: (curl: *CURL, builder: *String_Builder, video_id: string, gql_cursor_id_: string) -> (string, bool) {
                gql_cursor_id := gql_cursor_id_;
                // twitch_client_id := "kimne78kx3ncx6brgo4mv6wki5h1ko" // This is the Client ID of the Twitch Web App itself
                twitch_client_id := "kd1unb4b3q4t58fwlpcbzcbnm76a8fp"; // https://github.com/ihabunek/twitch-dl/issues/124#issuecomment-1537030937
                gql_url := "https://gql.twitch.tv/gql";
                body: string;
                if gql_cursor_id == "" {
                    body = sprint("[{\"operationName\":\"VideoCommentsByOffsetOrCursor\",\"variables\":{\"videoID\":\"%\",\"contentOffsetSeconds\":0},\"extensions\":{\"persistedQuery\":{\"version\":1,\"sha256Hash\":\"b70a3591ff0f4e0313d126c6a1502d79a1c02baebb288227c582044aa76adf6a\"}}}]", video_id);
                } else {
                    body = sprint("[{\"operationName\":\"VideoCommentsByOffsetOrCursor\",\"variables\":{\"videoID\":\"%\",\"cursor\":\"%\"},\"extensions\":{\"persistedQuery\":{\"version\":1,\"sha256Hash\":\"b70a3591ff0f4e0313d126c6a1502d79a1c02baebb288227c582044aa76adf6a\"}}}]", video_id, gql_cursor_id);
                }
                response_body, response_code, curl_code := request(curl, builder, gql_url, data = body, method = "POST", headers = .[sprint("Client-Id: %", twitch_client_id)]);

                success, root := json_parse_string(response_body);
                if !success return "", false;

                json_assert_array :: (using value: JSON_Value) -> []JSON_Value {
                    assert(type == .ARRAY, "%", type);
                    return array;
                }

                json_assert_object :: (using value: JSON_Value) -> *JSON_Object {
                    assert(type == .OBJECT, "%", type);
                    return object;
                }

                json_assert_string :: (using value: JSON_Value) -> string {
                    assert(type == .STRING, "%", type);
                    return str;
                }

                json_assert_number :: (using value: JSON_Value) -> float64 {
                    assert(type == .NUMBER, "%", type);
                    return number;
                }

                cursor := root;
                cursor = json_assert_array(cursor)[0];
                cursor = table_find_pointer(json_assert_object(cursor), "data").*;
                cursor = table_find_pointer(json_assert_object(cursor), "video").*;
                cursor = table_find_pointer(json_assert_object(cursor), "comments").*;
                if cursor.type == .NULL {
                    response_file_path :: "response.json";
                    write_entire_file(response_file_path, response_body);
                    log("Generated %", response_file_path);

                    request_file_path :: "request.json";
                    write_entire_file(request_file_path, body);
                    log("Generated %", request_file_path);
                    exit(69);
                }
                cursor = table_find_pointer(json_assert_object(cursor), "edges").*;
                edges := json_assert_array(cursor);
                for edge: edges {
                    cursor = edge;
                    cursor = table_find_pointer(json_assert_object(cursor), "cursor").*;
                    gql_cursor_id = json_assert_string(cursor);

                    cursor = edge;
                    cursor = table_find_pointer(json_assert_object(cursor), "node").*;
                    cursor = table_find_pointer(json_assert_object(cursor), "contentOffsetSeconds").*;
                    print("%,", json_assert_number(cursor).(int));

                    cursor = edge;
                    cursor = table_find_pointer(json_assert_object(cursor), "node").*;
                    cursor = table_find_pointer(json_assert_object(cursor), "commenter").*;
                    commenter: string;
                    if cursor.type != .NULL {
                        cursor = table_find_pointer(json_assert_object(cursor), "login").*;
                        commenter = json_assert_string(cursor);
                    } else {
                        // Apparent this may happen if the account got deleted after the stream
                        commenter = "<DELETED>";
                    }
                    print("%,", commenter);

                    cursor = edge;
                    cursor = table_find_pointer(json_assert_object(cursor), "node").*;
                    cursor = table_find_pointer(json_assert_object(cursor), "message").*;
                    cursor = table_find_pointer(json_assert_object(cursor), "userColor").*;
                    color: string;
                    if cursor.type != .NULL {
                        color = json_assert_string(cursor);
                        // Avoid generating dark user color
                        if color == "#000000" {
                            color = "#0000FF";
                        }
                    } else {
                        // Taken from https://discuss.dev.twitch.com/t/default-user-color-in-chat/385
                        // I don't know if it's still accurate, but I don't care, we just need some sort of
                        // default color
                        DEFAULT_COLORS :: string.[
                            "#FF0000", "#0000FF", "#00FF00",
                            "#B22222", "#FF7F50", "#9ACD32",
                            "#FF4500", "#2E8B57", "#DAA520",
                            "#D2691E", "#5F9EA0", "#1E90FF",
                            "#FF69B4", "#8A2BE2", "#00FF7F",
                        ];
                        index := (commenter[0] + commenter[commenter.count-1]).(int);
                        color = DEFAULT_COLORS[index%DEFAULT_COLORS.count];
                    }
                    print("%,", color);

                    cursor = edge;
                    cursor = table_find_pointer(json_assert_object(cursor), "node").*;
                    cursor = table_find_pointer(json_assert_object(cursor), "message").*;
                    cursor = table_find_pointer(json_assert_object(cursor), "fragments").*;
                    fragments := json_assert_array(cursor);
                    sb: String_Builder;
                    for fragment: fragments {
                        cursor = table_find_pointer(json_assert_object(fragment), "text").*;
                        print_to_builder(*sb, "%", json_assert_string(cursor));
                    }
                    print("\"%\"\n", builder_to_string(*sb));
                }
                return gql_cursor_id, true;
            }

            print("%\n", TWITCH_CHAT_DOWNLOADER_CSV_HEADER);
            gql_cursor_id, ok := query_messages_by_offset(curl, *builder, params.videoID, "");
            if !ok return false;
            while gql_cursor_id != "" {
                gql_cursor_id, ok = query_messages_by_offset(curl, *builder, params.videoID, gql_cursor_id);
                if !ok return false;
            }
            return true;
        },
    });

    table_add(*subcommands, "chapters", {
        description  = "Generate YouTube chapters list that is easily copy-pastable to the Video Description",
        run = (command_name: string, args: []string) -> bool {
            Params :: struct {
                markut := "MARKUT"; @"?Path to the MARKUT file";
            }

            success, params := parse_arguments(Params, args = args);
            if !success return false;

            ctx, ok := ctx_default();
            if !ctx_eval_markut_file(*ctx, null, params.markut, false) return false;
            if !ctx_finish_eval(*ctx) return false;

            print("Chapters:\n");
            for chapter: ctx.chapters {
                print("- % - %\n", millis_to_youtube_ts(chapter.timestamp), chapter.label);
            }

            return true;
        },
    });

    table_add(*subcommands, "version", {
        description = "Print the current version of markut",
        run = (name: string, args: []string) -> bool {
            print("markut");
            if GIT_HASH {
                print(" commit %", GIT_HASH);
            }
            print("\n");
            print("Build time: %\n", BUILD_TIME);
            print("Compiler version: %\n", COMPILER_VERSION);
            return true;
        },
    });
}

usage :: (program_name: string) {
    names: [..]string;
    for _, name: subcommands {
        array_add(*names, name);
    }
    intro_sort(names, compare_strings);
    print("Usage: % <SUBCOMMAND> [OPTIONS]\n", program_name);
    print("SUBCOMMANDS:\n");
    for name: names {
        print("    % - %\n", name, table_find_pointer(*subcommands, name).description);
    }
    print("ENVARS:\n");
    print("    FFMPEG_PREFIX      Prefix path for a custom ffmpeg distribution\n");
    print("FILES:\n");
    print("    $HOME/.markut      File that is always evaluated automatically before the MARKUT file\n");
}

main :: () {
    subcommands_init();
    funcs_init();

    args := get_command_line_arguments();

    program_name := shift(*args);

    if !args {
        usage(program_name);
        log_error("ERROR: No subcommand is provided\n");
        exit(1);
    }

    name := shift(*args);
    subcommand := table_find_pointer(*subcommands, name);
    if !subcommand {
        usage(program_name);
        log_error("ERROR: Unknown subcommand %\n", name);
        exit(1);
    }
    if !subcommand.run(name, args) {
        exit(1);
    }
}

#import "Hash_Table";
#import "String";
#import "File";
#import "File_Utilities";
#import "Sort";
#import "IntroSort";
#import "System";
#import "POSIX";
#import "Command_Line";
Hash :: #import "Hash";
Process :: #import "Process";
#import "jaison";
#import "Curl";

#load "lexer.jai";
#load "option.jai";
#load "utf8.jai";
#load "xml.jai";
#load "ring.jai";
#load "utils.jai";
#load "ytt.jai";
#load "merge_sort.jai";
#load "sha1.jai";
#load "millis.jai";

// TODO: Catch all the places where loc is passed to print without loc_string() with a meta program
// TODO: Command_Line should display the default values
// TASK(20260910-114816): Consider rewritting Markut in a better language
// TASK(20261122-194158): Allow rendering chunks in parallel
