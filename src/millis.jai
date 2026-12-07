Millis :: #type,distinct s64;

// TASK(20260910-114855): We really need more precise error reported for timestamp tokens.
parse_ss_and_ms :: (s: string, loc: Source_Code_Location) -> (ss: int, ms: Millis, ok: bool) {
    comps := split(s, ".");
    if comps.count == {
    case 2;
        ss, success, remainder := to_integer(comps[0]);
        if !success || remainder != "" {
            log_error("%: ERROR: invalid seconds \"%\"", loc_string(loc), comps[0]);
            return 0, 0, false;
        }
        ms: Millis = 0;
        for i: 0..2 {
            ms = ms*10;
            if i < comps[1].count {
                if !is_digit(comps[1][i]) {
                    log_error("%: ERROR: invalid milliseconds \"%\"", loc_string(loc), comps[1]);
                    return 0, 0, false;
                }
                ms += (comps[1][i] - "0").(Millis);
            }
        }
        return ss, ms, true;
    case 1;
        ss, success, remainder := to_integer(comps[0]);
        if !success || remainder != "" {
            log_error("%: ERROR: invalid seconds \"%\"", loc_string(loc), comps[0]);
            return 0, 0, false;
        }
        ms: Millis = 0;
        return ss, ms, true;
    case;
        log_error("%: ERROR: Unexpected amount of components in the seconds (%): \"%\"", loc_string(loc), comps.count, s);
        return 0, 0, false;
    }
}

#run {
    ss, ms, ok := parse_ss_and_ms("69.420", #location());
    assert(ok);
    assert(ss == 69);
    assert(ms == 420);
}

ts_to_millis :: (ts: string, loc: Source_Code_Location) -> (millis: Millis, ok: bool) {
    mm, hh, ss := 0, 0, 0;
    ms: Millis = 0;
    index := 0;
    comps := split(ts, ":"); 
    success: bool;
    remainder: string;
    if comps.count == {
    case 3;
        hh, success, remainder = to_integer(comps[index]);
        if !success || remainder != "" {
            log_error("%: ERROR: invalid hours \"%\"", loc_string(loc), comps[index]);
            return 0, false;
        }
        index += 1;
        #through;
    case 2;
        mm, success, remainder = to_integer(comps[index]);
        if !success || remainder != "" {
            log_error("%: ERROR: invalid minutes \"%\"", loc_string(loc), comps[index]);
            return 0, false;
        }
        index += 1;
        #through;
    case 1;
        ss, ms, success = parse_ss_and_ms(comps[index], loc);
        if !success return 0, false;
        return (60*60*1000*hh + 60*1000*mm + ss*1000 + ms).(Millis), true;
    case;
        log_error("%: ERROR: Unexpected amount of components in the timestamp (%): \"%\"", loc_string(loc), comps.count, ts);
        return 0, false;
    }
}

#run {
    millis, ok := ts_to_millis("69", #location());
    assert(ok);
    assert(millis == 69000);
    hh, mm, ss, ms, sign := decompose_millis(millis);
    assert(hh == 0);
    assert(mm == 1);
    assert(ss == 9);
    assert(ms == 0);
    assert(sign == "");

    millis, ok = ts_to_millis("0.069", #location());
    assert(ok);
    assert(millis == 69);
    hh, mm, ss, ms, sign = decompose_millis(millis);
    assert(hh == 0);
    assert(mm == 0);
    assert(ss == 0);
    assert(ms == 69);
    assert(sign == "");

    millis, ok = ts_to_millis("1:00.69", #location());
    assert(ok);
    assert(millis == 60690);
    hh, mm, ss, ms, sign = decompose_millis(millis);
    assert(hh == 0);
    assert(mm == 1);
    assert(ss == 0);
    assert(ms == 690);
    assert(sign == "");

    millis, ok = ts_to_millis("2:01:00.69", #location());
    assert(ok);
    assert(millis == 7260690);
    hh, mm, ss, ms, sign = decompose_millis(millis);
    assert(hh == 2);
    assert(mm == 1);
    assert(ss == 0);
    assert(ms == 690);
    assert(sign == "");
}

decompose_millis :: (millis: Millis) -> (hh: int, mm: int, ss: int, ms: int, sign: string) {
    sign := "";
    if millis < 0 {
        sign = "-";
        millis = -millis;
    }
    hh : int = xx millis / 1000 / 60 / 60;
    mm : int = xx millis / 1000 / 60 % 60;
    ss : int = xx millis / 1000 % 60;
    ms : int = xx millis % 1000;
    return hh, mm, ss, ms, sign;
}

#run {
    hh, mm, ss, ms, sign := 16, 24, 47, 420, "";
    millis := (hh*60*60*1000 + mm*60*1000 + ss*1000 + ms).(Millis);
    hh, mm, ss, ms, sign = decompose_millis(millis);
    assert(hh == 16 && mm == 24 && ss == 47 && ms == 420 && sign == "");
    hh, mm, ss, ms, sign = decompose_millis(-millis);
    assert(hh == 16 && mm == 24 && ss == 47 && ms == 420 && sign == "-");
}

// Timestamp format used by Markut Language
millis_to_ts :: (millis: Millis) -> string {
    hh, mm, ss, ms, sign := decompose_millis(millis);
    hhf := formatInt(hh, minimum_digits = 2);
    mmf := formatInt(mm, minimum_digits = 2);
    ssf := formatInt(ss, minimum_digits = 2);
    msf := formatInt(ms, minimum_digits = 3);
    return sprint("%%:%:%.%", sign, hhf, mmf, ssf, msf);
}

#run {
    hh, mm, ss, ms := 16, 04, 47, 420;
    millis := (hh*60*60*1000 + mm*60*1000 + ss*1000 + ms).(Millis);
    assert(millis_to_ts(millis) == "16:04:47.420");
    assert(millis_to_ts(-millis) == "-16:04:47.420");
}

// Timestamp format used on YouTube
millis_to_youtube_ts :: (millis: Millis) -> string {
    hh, mm, ss, _, sign := decompose_millis(millis);
    hhf := formatInt(hh, minimum_digits = 2);
    mmf := formatInt(mm, minimum_digits = 2);
    ssf := formatInt(ss, minimum_digits = 2);
    return sprint("%%:%:%", sign, hhf, mmf, ssf);
}

#run {
    hh, mm, ss, ms := 16, 04, 47, 420;
    millis := (hh*60*60*1000 + mm*60*1000 + ss*1000 + ms).(Millis);
    assert(millis_to_youtube_ts(millis) == "16:04:47");
    assert(millis_to_youtube_ts(-millis) == "-16:04:47");
}


// Timestamp format used by SubRip https://en.wikipedia.org/wiki/SubRip that we
// use for generating the chat in subtitles on YouTube
millis_to_subrip_ts :: (millis: Millis) -> string {
    hh, mm, ss, ms, sign := decompose_millis(millis);
    hhf := formatInt(hh, minimum_digits = 2);
    mmf := formatInt(mm, minimum_digits = 2);
    ssf := formatInt(ss, minimum_digits = 2);
    msf := formatInt(ms, minimum_digits = 3);
    return sprint("%%:%:%,%", sign, hhf, mmf, ssf, msf);
}

#run {
    hh, mm, ss, ms := 16, 04, 47, 420;
    millis := (hh*60*60*1000 + mm*60*1000 + ss*1000 + ms).(Millis);
    assert(millis_to_subrip_ts(millis) == "16:04:47,420");
    assert(millis_to_subrip_ts(-millis) == "-16:04:47,420");
}

millis_to_secs_for_ffmpeg :: (millis: Millis) -> string {
	return sprint("%.%", millis/1000, formatInt(millis%1000, minimum_digits = 3));
}

#run {
    assert(millis_to_secs_for_ffmpeg(690) == "0.690");
    assert(millis_to_secs_for_ffmpeg(69420) == "69.420");
}
