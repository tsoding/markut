// MIT License
//
// Copyright (c) 2025 Kam1k4dze
// Copyright (c) 2026 rexim
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

// Ported from https://github.com/Kam1k4dze/SubChat commit 21e18e3ccb9e16ce9b11cf68b9a54d84d2858317

// END //////////////////////////////

MAX_VALUE :: 254;

Color :: struct {
    r: u8;
    g: u8;
    b: u8;
    a: u8;
}

#assert(size_of(Color) == size_of(u32));

color_equals :: inline (a: Color, b: Color) -> bool {
    return (*a).(*u32).* == (*b).(*u32).*;
}

color_hash :: (a: Color) -> u32 {
    return (*a).(*u32).*;
}

hex_to_int :: (c: u8) -> int {
    if "0"[0] <= c && c <= "9"[0] {
        return c - "0";
    }
    if "A"[0] <= c && c <= "F"[0] {
        return c - "A"[0] + 10;
    }
    if "a"[0] <= c && c <= "f"[0] {
        return c - "a"[0] + 10;
    }
    return 0;
}

parse_hex_color :: (hex: string) -> Color {
    if hex.count == 0 return .{};

    cleaned := copy_string(hex);
    if cleaned[0] == "#" {
        cleaned.data  += 1;
        cleaned.count -= 1;
    }

    // Convert to uppercase for consistency
    to_upper_in_place(cleaned);

    r, g, b, a: u8;

    // Support formats:
    // - #RGB : 3-digit, assume opaque (alpha = maxValue)
    // - #RGBA : 4-digit, includes alpha
    // - #RRGGBB : 6-digit, assume opaque
    // - #RRGGBBAA : 8-digit, includes alpha
    if cleaned.count == 3 {
        r = (hex_to_int(cleaned[0]) * 16 + hex_to_int(cleaned[0])).(u8);
        g = (hex_to_int(cleaned[1]) * 16 + hex_to_int(cleaned[1])).(u8);
        b = (hex_to_int(cleaned[2]) * 16 + hex_to_int(cleaned[2])).(u8);
        a = MAX_VALUE;
    } else if cleaned.count == 4 {
        r = (hex_to_int(cleaned[0]) * 16 + hex_to_int(cleaned[0])).(u8);
        g = (hex_to_int(cleaned[1]) * 16 + hex_to_int(cleaned[1])).(u8);
        b = (hex_to_int(cleaned[2]) * 16 + hex_to_int(cleaned[2])).(u8);
        a = (hex_to_int(cleaned[3]) * 16 + hex_to_int(cleaned[3])).(u8);
    } else if cleaned.count == 6 {
        r = (hex_to_int(cleaned[0]) * 16 + hex_to_int(cleaned[1])).(u8);
        g = (hex_to_int(cleaned[2]) * 16 + hex_to_int(cleaned[3])).(u8);
        b = (hex_to_int(cleaned[4]) * 16 + hex_to_int(cleaned[5])).(u8);
        a = MAX_VALUE;
    } else if cleaned.count == 8 {
        r = (hex_to_int(cleaned[0]) * 16 + hex_to_int(cleaned[1])).(u8);
        g = (hex_to_int(cleaned[2]) * 16 + hex_to_int(cleaned[3])).(u8);
        b = (hex_to_int(cleaned[4]) * 16 + hex_to_int(cleaned[5])).(u8);
        a = (hex_to_int(cleaned[6]) * 16 + hex_to_int(cleaned[7])).(u8);
    }
    return .{r, g, b, a};
}

to_hex_string :: (using color: Color) -> string {
    fr := formatInt(r, base = 16, minimum_digits = 2);
    fg := formatInt(g, base = 16, minimum_digits = 2);
    fb := formatInt(b, base = 16, minimum_digits = 2);
    fa := formatInt(a, base = 16, minimum_digits = 2);
    s: string;
    if a != MAX_VALUE {
        s = sprint("#%%%%", fr, fg, fb, fa);
    } else {
        s = sprint("#%%%", fr, fg, fb);
    }
    to_upper_in_place(s);
    return s;
}

to_string :: to_hex_string;

User :: struct {
    name: string;
    color: Color;
}

// A single wrapped chat line.
Chat_Line :: struct {
    user: Option(User);
    text: string;
}

Edge_Type :: enum {
    NONE;
    HARD_SHADOW;
    BEVEL;
    GLOW_OUTLINE;
    SOFT_SHADOW;
}

Font_Style :: enum {
    DEFAULT;
    MONOSPACED; // Courier New
    PROPORTIONAL; // Times New Roman
    MONOSPACED_SANS; // Lucida Console
    PROPORTIONAL_SANS; // Roboto
    CASUAL; // Comic Sans!
    CURSIVE; // Monotype Corsiva
    SMALL_CAPITALS; // (Arial with font-variant: small-caps)
}

Text_Alignment :: enum {
    LEFT;
    RIGHT;
    CENTER;
}

Chat_Params :: struct {
    text_bold: bool;
    text_italic: bool;
    text_underline: bool;

    text_foreground_color: Color = .{254, 254, 254, 254};
    text_background_color: Color = .{254, 254, 254, 0};
    text_edge_color: Color = .{0, 0, 0, 254};

    text_edge_type: Edge_Type = .SOFT_SHADOW;
    font_style: Font_Style = .MONOSPACED_SANS;
    font_size_percent: int;

    text_alignment: Text_Alignment = .LEFT;
    horizontal_margin: int = 71;
    vertical_spacing: int = -1;

    username_separator: string = ": ";
    max_chars_per_line: int = 25;
    total_display_lines: int = 13;
}

Batch :: struct {
    time: Millis;
    lines: []Chat_Line;
}

// A single parsed chat message.
Ytt_Chat_Message :: struct {
    time: Millis;
    user: User;
    message: string;
}

generate_batches :: (messages: []Ytt_Chat_Message, params: Chat_Params = .{}) -> []Batch {
    batches: [..]Batch;
    current_lines: Ring(Chat_Line);
    ring_reset_to_capacity(*current_lines, params.total_display_lines);
    for msg: messages {
        username, wrapped := wrap_message(msg.user.name, params.username_separator, msg.message, params.max_chars_per_line);
        if wrapped.count == 0 {
            continue;
        }

        ring_add(*current_lines, {
            user = Some(User.{
                username,
                msg.user.color,
            }),
            text = wrapped[0],
        });

        for i: 1..wrapped.count-1 {
            ring_add(*current_lines, {
                user = {},
                text = wrapped[i],
            });
        }
        if batches.count > 0 && batches[batches.count - 1].time == msg.time {
            continue;
        }
        array_add(*batches, {
            time = msg.time,
            lines = ring_to_array(current_lines),
        });
    }
    return batches;
}

wrap_message :: (username_: string, separator_: string, message: string, max_width: int) -> (string, []string) {
    username  := username_;
    separator := separator_;
    lines: [..]string;
    available_space := max_width;
    if utf8_length(username) > max_width {
        username = utf8_substr(username, max_width);
        array_add(*lines, "");
    } else {
        available_space -= utf8_length(username);
    }

    if utf8_length(separator) > available_space {
        separator = utf8_substr(separator, available_space);
    }
    array_add(*lines, separator);
    available_space -= utf8_length(separator);

    first_word := true;
    for word_: parse_tokens(message) {
        word := word_;
        big_word := false;
        while utf8_length(word) > max_width {
            big_word = true;
            if available_space < 2 {
                available_space = max_width;
                array_add(*lines, utf8_substr(word, available_space));
                first_word = false;
            } else {
                if !first_word {
                    lines[lines.count-1] = join(lines[lines.count-1], " ");
                    available_space -= 1;
                }
                lines[lines.count-1] = join(lines[lines.count-1], utf8_substr(word, available_space));
                first_word = false;
            }
            word = utf8_consume(word, available_space); // add split
            available_space = 0;
        }
        if big_word {
            //if utf8_length(word) < available_space word += " "
            array_add(*lines, word);
            available_space = max_width - utf8_length(word);
            first_word = false;
            continue;
        }
        if utf8_length(word) < available_space {
            if !first_word {
                lines[lines.count-1] = join(lines[lines.count-1], " ");
                available_space -= 1;
            }
            lines[lines.count-1] = join(lines[lines.count-1], word);
            available_space -= utf8_length(word);
        } else {
            //if utf8_length(word) < max_width word += " "
            array_add(*lines, word);
            available_space = max_width - utf8_length(word);
        }
        first_word = false;
    }
    //    for (const auto& line :lines){
    //        assert(utf8_length(line)<=max_width);
    //    }
    return username, lines;
}

generate_xml :: (batches: []Batch, params: Chat_Params = .{}) -> string {
    doc: Document;

    color_indices: Table(Color, string, given_compare_function = color_equals, given_hash_function = color_hash);
    table_add(*color_indices, params.text_foreground_color, "");
    // Not optimal, but I want to factor out messages
    for m: batches {
        for l: m.lines {
            if l.user.is_some {
                if !table_contains(*color_indices, l.user.unwrap.color) {
                    table_add(*color_indices, l.user.unwrap.color, "");
                }
            }
        }
    }

    sorted_colors: [..]Color;
    for _, color: color_indices {
        array_add(*sorted_colors, color);
    }
    merge_sort(sorted_colors, (a: Color, b: Color) -> int {
        return compare_strings(to_hex_string(a,, allocator = temp), to_hex_string(b,, allocator = temp));
    });

    root := new_element(*doc, "timedtext");
    set_attribute(root, "format", "3");
    insert_first_child(*doc, node(root));

    head := new_element(*doc, "head");
    insert_end_child(root, node(head));
    body := new_element(*doc, "body");
    insert_end_child(root, node(body));

    // Create pen elements for each unique color.
    pen_index := 0;
    // for *color_index, color: color_indices {
    for color: sorted_colors {
        color_index := table_find_pointer(*color_indices, color);
        pen := new_element(*doc, "pen");
        set_attribute(pen, "id", sprint("%", pen_index));
        if params.text_bold {
            set_attribute(pen, "b", "1");
        } else {
            set_attribute(pen, "b", "0");
        }
        if params.text_italic {
            set_attribute(pen, "i", "1");
        } else {
            set_attribute(pen, "i", "0");
        }
        if params.text_underline {
            set_attribute(pen, "u", "1");
        } else {
            set_attribute(pen, "u", "0");
        }

        // Use the friendly text_foreground_color if it differs from default white.
        set_attribute(pen, "fc", to_string(color));
        set_attribute(pen, "fo", sprint("%", params.text_foreground_color.a.(int)));
        set_attribute(pen, "bc", to_string(params.text_background_color));
        set_attribute(pen, "bo", sprint("%", params.text_background_color.a.(int)));

        // Set edge attributes if provided.
        text_edge_type  := sprint("%", params.text_edge_type.(int));
        if text_edge_type.count != 0 {
            set_attribute(pen, "ec", to_string(params.text_edge_color));
            set_attribute(pen, "et", text_edge_type);
        }

        set_attribute(pen, "fs", sprint("%", params.font_style.(int)));
        set_attribute(pen, "sz", sprint("%", params.font_size_percent));
        insert_end_child(head, node(pen));
        color_index.* = sprint("%", pen_index);
        pen_index += 1;
    }

    // Create workspace element for whatever reason.
    ws := new_element(*doc, "ws");
    set_attribute(ws, "id", "1"); // default workspace id
    set_attribute(ws, "ju", sprint("%", params.text_alignment.(int)));
    insert_end_child(head, node(ws));

    // Create window position (wp) elements.
    for i: 0..params.total_display_lines-1 {
        wp := new_element(*doc, "wp");
        set_attribute(wp, "id", sprint("%", i));
        set_attribute(wp, "ap", "0"); // anchor point
        set_attribute(wp, "ah", sprint("%", params.horizontal_margin));
        set_attribute(wp, "av", sprint("%", i * params.vertical_spacing));
        insert_end_child(head, node(wp));
    }
    // Zero-width space (ZWSP) as a UTF-8 string.
    default_pen := table_find_pointer(*color_indices, params.text_foreground_color).*;
    ZWSP :: "\xE2\x80\x8B";
    for batch_index: 0..batches.count-2 {
        batch := batches[batch_index];
        next_batch := batches[batch_index + 1];
        if (params.vertical_spacing == -1) {
            p_elem := new_element(*doc, "p");
            set_attribute(p_elem, "t", sprint("%", batch.time.(int)));
            duration := next_batch.time - batch.time;
            set_attribute(p_elem, "d", sprint("%", duration.(int)));
            set_attribute(p_elem, "wp", "0");
            set_attribute(p_elem, "ws", "1");
            set_attribute(p_elem, "p", default_pen);
            link_end_child(p_elem, node(new_text(*doc, "")));

            for line: batch.lines {
                if line.user.is_some {
                    s_user := new_element(*doc, "s");
                    set_attribute(s_user, "p", table_find_pointer(*color_indices, line.user.unwrap.color).*);
                    user_text := line.user.unwrap.name;
                    set_text(s_user, user_text);
                    insert_end_child(p_elem, node(s_user));
                    link_end_child(p_elem, node(new_text(*doc, ZWSP)));
                }
                s_text := new_element(*doc, "s");
                set_attribute(s_text, "p", default_pen);
                set_text(s_text, line.text);
                insert_end_child(p_elem, node(s_text));
                link_end_child(p_elem, node(new_text(*doc, "\n")));
            }
            insert_end_child(body, node(p_elem));
        } else {
            for line, idx: batch.lines {
                p_elem := new_element(*doc, "p");
                set_attribute(p_elem, "t", sprint("%", batch.time.(int)));
                duration := next_batch.time - batch.time;
                set_attribute(p_elem, "d", sprint("%", duration.(int)));
                set_attribute(p_elem, "wp", sprint("%", idx));
                set_attribute(p_elem, "ws", "1");
                set_attribute(p_elem, "p", default_pen);

                link_end_child(p_elem, node(new_text(*doc, "")));
                if line.user.is_some {
                    s_user := new_element(*doc, "s");
                    set_attribute(s_user, "p", table_find_pointer(*color_indices, line.user.unwrap.color).*);
                    user_text := line.user.unwrap.name;
                    set_text(s_user, user_text);
                    insert_end_child(p_elem, node(s_user));
                    link_end_child(p_elem, node(new_text(*doc, ZWSP)));
                }

                s_text := new_element(*doc, "s");
                set_attribute(s_text, "p", default_pen);
                set_text(s_text, line.text);
                insert_end_child(p_elem, node(s_text));
                link_end_child(p_elem, node(new_text(*doc, "")));

                insert_end_child(body, node(p_elem));
            }
        }
    }

    return to_string(doc);
}
