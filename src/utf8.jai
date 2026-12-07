// Returns the number of UTF‑8 code points in s.
utf8_length :: (s: string) -> int {
    count := 0;
    for :utf8_iter s {
        count += 1;
    }
	return count;
}

// Returns the first 'count' UTF‑8 code points of s.
utf8_substr :: (s_: string, count: int) -> string {
    s := s_;
    result: string;
    result.data = s.data;
    while count > 0 {
        code, bytes, success := character_utf8_to_utf32(s.data, s.count);
        if success != .CONVERSION_OK break;
        result.count += bytes;
        s.data       += bytes;
        s.count      -= bytes;
        count -= 1;
    }
	return result;
}

// Returns the remainder of s after consuming the first 'count' UTF‑8 code points.
utf8_consume :: (s_: string, count: int) -> string {
    s := s_;
    while s && count > 0 {
        _, success := utf8_next_character(*s);
        if success !=. CONVERSION_OK break;
        count -= 1;
    }
	return s;
}

#run {
    s :: "привет";
    assert(utf8_length(s) == 6);
    assert(utf8_substr(s, 3)  == "при");
    assert(utf8_consume(s, 3) == "вет");
}

#import "Basic";
#import "Unicode";
