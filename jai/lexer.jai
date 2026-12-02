Token_Kind :: enum {
    EOF;
    SYMBOL;
    STRING;
    BRACKET_OPEN;
    BRACKET_CLOSE;
    CURLY_OPEN;
    CURLY_CLOSE;
    PAREN_OPEN;
    PAREN_CLOSE;
    ELLIPSIS;
    ASTERISK;
    TIMESTAMP;
    DASH;
    PLUS;
}

token_kind_name :: (kind: Token_Kind) -> string {
    if #complete kind == {
    case .EOF;           return "end of file";
    case .SYMBOL;        return "symbol";
    case .STRING;        return "string literal";
    case .BRACKET_OPEN;  return "open bracket";
    case .BRACKET_CLOSE; return "close bracket";
    case .CURLY_OPEN;    return "open curly";
    case .CURLY_CLOSE;   return "close curly";
    case .PAREN_OPEN;    return "open paren";
    case .PAREN_CLOSE;   return "close paren";
    case .ELLIPSIS;      return "ellipsis";
    case .ASTERISK;      return "asterisk";
    case .TIMESTAMP;     return "timestamp";
    case .DASH;          return "dash";
    case .PLUS;          return "plus";
    }
}

loc_string :: (using loc: Source_Code_Location) -> string {
	return sprint("%:%:%", fully_pathed_filename, line_number+1, character_number+1);
}

Token :: struct {
    kind: Token_Kind;
    text: string;
    timestamp: Millis;
    loc: Source_Code_Location;
}

Lexer :: struct {
    content: string;
    file_path: string;
    row, cur, bol: int;
    peek_buf: Token;
    peek_full: bool;
}

new_lexer :: (content: string, file_path_for_location_reporting: string) -> Lexer {
    return {
        content = content,
        file_path = file_path_for_location_reporting,
    };
}

Literal_Token :: struct {
    text: string;
    kind: Token_Kind;
}

LITERAL_TOKENS :: Literal_Token.[
    {text = "[",   kind = .BRACKET_OPEN  },
    {text = "]",   kind = .BRACKET_CLOSE },
    {text = "{",   kind = .CURLY_OPEN    },
    {text = "}",   kind = .CURLY_CLOSE   },
    {text = "(",   kind = .PAREN_OPEN    },
    {text = ")",   kind = .PAREN_CLOSE   },
    {text = "...", kind = .ELLIPSIS      },
    {text = "*",   kind = .ASTERISK      },
    {text = "-",   kind = .DASH          },
    {text = "+",   kind = .PLUS          },
];

lexer_chop_char :: (using lexer: *Lexer) {
    if cur >= content.count return;
    x := content[cur];
    cur += 1;
    if x == "\n" {
        row += 1;
        bol = cur;
    }
}

lexer_chop_chars :: (using lexer: *Lexer, n: int) {
    while cur < content.count && n > 0 {
        lexer_chop_char(lexer);
        n -= 1;
    }
}

lexer_drop_line :: (using lexer: *Lexer) {
    while cur < content.count && content[cur] != "\n" {
        lexer_chop_char(lexer);
    }
    if cur < content.count {
        lexer_chop_char(lexer);
    }
}

lexer_trim_left :: (using lexer: *Lexer) {
    while cur < content.count && is_space(content[cur]) {
        lexer_chop_char(lexer);
    }
}

lexer_prefix :: (using lexer: *Lexer, prefix: string) -> bool {
    for i: 0..prefix.count-1 {
        if cur+i >= content.count return false;
        if content[cur+i] != prefix[i] return false;
    }
    return true;
}

lexer_loc :: (using lexer: *Lexer) -> Source_Code_Location {
    return {
        fully_pathed_filename = file_path,
        line_number           = row,
        character_number      = cur - bol,
    };
}

lexer_chop_hex_byte_value :: (using lexer: *Lexer) -> (result: u8, ok: bool) {
    result: u8 = 0;
    for i: 0..1 {
        if cur >= content.count {
            log_error("%: ERROR: Unfinished hexadecimal value of a byte. Expected 2 hex digits, but got %.", loc_string(lexer_loc(lexer)), i);
            return 0, false;
        }
        x := content[cur];
        if "0"[0] <= x && x <= "9"[0] {
            result = result*0x10 + x - "0"[0];
        } else if "a"[0] <= x && x <= "f"[0] {
            result = result*0x10 + x - "a"[0] + 10;
        } else if "A"[0] <= x && x <= "F"[0] {
            result = result*0x10 + x - "A"[0] + 10;
        } else {
            log_error("%: ERROR: Expected hex digit, but got `%`", loc_string(lexer_loc(lexer)), string.{ data = *x, count = 1 });
            return 0, false;
        }
        lexer_chop_char(lexer);
    }
    return result, true;
}

lexer_chop_str_lit :: (using lexer: *Lexer) -> (lit: string, ok: bool) {
    if cur >= content.count return "", false;

    quote := content[cur];
    lexer_chop_char(lexer);
    begin := cur;

    lit: String_Builder;
    while loop := cur < content.count {
        if content[cur] == "\\" {
            lexer_chop_char(lexer);
            if cur >= content.count {
                log_error("%: ERROR: Unfinished escape sequence", loc_string(lexer_loc(lexer)));
                return "", false;
            }

            if content[cur] == {
            case "0";
                append(*lit, 0);
                lexer_chop_char(lexer);
            case "n";
                append(*lit, "\n");
                lexer_chop_char(lexer);
            case "r";
                append(*lit, "\r");
                lexer_chop_char(lexer);
            case "\\";
                append(*lit, "\\");
                lexer_chop_char(lexer);
            case "x";
                lexer_chop_char(lexer);
                byte, ok := lexer_chop_hex_byte_value(lexer);
                if !ok return "", false;
                append(*lit, byte);
            case;
                if content[cur] == quote {
                    append(*lit, quote);
                    lexer_chop_char(lexer);
                } else {
                    log_error("%: ERROR: Unknown escape sequence starting with %", loc_string(lexer_loc(lexer)), content[cur]);
                    return "", false;
                }
            }
        } else {
            if content[cur] == quote break loop;
            append(*lit, content[cur]);
            lexer_chop_char(lexer);
        }
    }

    if cur >= content.count || content[cur] != quote {
        loc := Source_Code_Location.{
            fully_pathed_filename = file_path,
            line_number           = row,
            character_number      = begin,
        };
        log_error("%: ERROR: Expected '%' at the end of this string literal", loc_string(loc), string.{data = *quote, count = 1});
        return "", false;
    }
    lexer_chop_char(lexer);

    return builder_to_string(*lit), true;
}

is_symbol_start :: inline (ch: u8) -> bool {
    return is_alpha(ch) || ch == "_";
}

is_symbol :: is_alnum;

is_timestamp :: inline (ch: u8) -> bool {
    return is_digit(ch) || ch == ":" || ch == ".";
}

lexer_chop_token :: (using lexer: *Lexer) -> (token: Token, ok: bool) {
    while cur < content.count {
        lexer_trim_left(lexer);

        if lexer_prefix(lexer, "//") {
            lexer_drop_line(lexer);
            continue;
        }

        if lexer_prefix(lexer, "/*") {
            while cur < content.count && !lexer_prefix(lexer, "*/") {
                lexer_chop_char(lexer);
            }
            if lexer_prefix(lexer, "*/") {
                lexer_chop_chars(lexer, 2);
            }
            continue;
        }

        break;
    }

    token: Token;
    token.kind = .EOF;
    token.loc = lexer_loc(lexer);

    if cur >= content.count return token, true;

    if is_digit(content[cur]) {
        token.kind = .TIMESTAMP;
        begin := cur;

        while cur < content.count && is_timestamp(content[cur]) {
            lexer_chop_char(lexer);
        }

        ok: bool;
        token.text = slice(content, begin, cur - begin);
        token.timestamp, ok = ts_to_millis(token.text, token.loc);
        return token, ok;
    }

    if is_symbol_start(content[cur]) {
        begin := cur;

        while cur < content.count && is_symbol(content[cur]) {
            lexer_chop_char(lexer);
        }

        token.kind = .SYMBOL;
        token.text = slice(content, begin, cur - begin);
        return token, true;
    }

    if content[cur] == "\"" || content[cur] == "'" {
        lit, ok := lexer_chop_str_lit(lexer);
        if !ok return token, false;
        token.kind = .STRING;
        token.text = lit;
        return token, true;
    }

    for LITERAL_TOKENS {
        if lexer_prefix(lexer, it.text) {
            token.kind = it.kind;
            token.text = it.text;
            lexer_chop_chars(lexer, it.text.count);
            return token, true;
        }
    }

    log_error("%: ERROR: Invalid token", loc_string(lexer_loc(lexer)));
    return token, false;
}

lexer_peek :: (using lexer: *Lexer) -> (token: Token, ok: bool) {
    token: Token;
    ok: bool;
	if !peek_full {
		token, ok = lexer_chop_token(lexer);
		if !ok return token, false;
		peek_full = true;
		peek_buf = token;
	} else {
		token = peek_buf;
	}
	return token, true;
}

lexer_next :: (using lexer: *Lexer) -> (token: Token, ok: bool) {
    token: Token;
    ok: bool;
	if peek_full {
		token = peek_buf;
		peek_full = false;
		return token, true;
	}

	token, ok = lexer_chop_token(lexer);
	return token, ok;
}

#run {
    SOURCE :: #string END
symbol
"string"
[ ]
{ }
( )
...   /* multi-line comments */
* - + // one line comments
23:59:59.420
END
    lexer := new_lexer(SOURCE, #file);
    token, ok := lexer_next(*lexer);
    token_kinds: [..]Token_Kind;
    while ok && token.kind != .EOF {
        array_add(*token_kinds, token.kind);
        token, ok = lexer_next(*lexer);
    }
    assert(enum_values_as_s64(Token_Kind).count == 14, "Amount of token kinds have changed");
    assert(array_equals(token_kinds, [.SYMBOL, .STRING, .BRACKET_OPEN, .BRACKET_CLOSE, .CURLY_OPEN, .CURLY_CLOSE, .PAREN_OPEN, .PAREN_CLOSE, .ELLIPSIS, .ASTERISK, .DASH, .PLUS, .TIMESTAMP]));
}
