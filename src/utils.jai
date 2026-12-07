// Things that should've been probably supplied by Jai itself

parse_tokens :: (s: string) -> []string {
    result: [..]string;
    while true {
        value, success := parse_token (*s, delimiters = "");
        if !success break;
        array_add(*result, value);
    }
    return result;
}

array_equals :: (xs: []$T, ys: []T) -> bool {
    if xs.count != ys.count return false;
    for x, i: xs {
        y := ys[i];
        if x != y return false;
    }
    return true;
}

#run {
    s :: "   hello   world= foo   bar";
    assert(array_equals(parse_tokens(s), .["hello", "world=", "foo", "bar"]));
}

pad_start :: (width: int, s: string) -> string {
    if s.count >= width return s;
    sb: String_Builder;
    count := width - s.count;
    while count > 0 {
        append(*sb, " ");
        count -= 1;
    }
    append(*sb, s);
    return builder_to_string(*sb);
}

pad_end :: (width: int, s: string) -> string {
    if s.count >= width return s;
    sb: String_Builder;
    append(*sb, s);
    count := width - s.count;
    while count > 0 {
        append(*sb, " ");
        count -= 1;
    }
    return builder_to_string(*sb);
}

#run {
    assert(pad_start(10, "hello") == "     hello");
    assert(pad_end(10, "hello")   == "hello     ");
}

shift :: (xs: *[]$T) -> T {
    result := xs.*[0];
    xs.count -= 1;
    xs.data  += 1;
    return result;
}

shift :: inline (xs: *string) -> u8 {
    return shift(xs.(*[]u8));
}
