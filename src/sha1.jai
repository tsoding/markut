// Translated from https://github.com/tsoding/teenysha1

SHA1_SIZE :: 20;

digest32 :: #type [5]u32;
digest8  :: #type [SHA1_SIZE]u8;

SHA1 :: struct {
    digest: digest32;
    block: [64]u8;
    block_byte_index: u64;
    byte_count: u64;
}

sha1_reset :: (using sha1: *SHA1) {
    digest[0] = 0x67452301;
    digest[1] = 0xEFCDAB89;
    digest[2] = 0x98BADCFE;
    digest[3] = 0x10325476;
    digest[4] = 0xC3D2E1F0;
    block_byte_index = 0;
    byte_count = 0;
}

sha1_process_string :: (sha1: *SHA1, s: string) {
    sha1_process_bytes(sha1, s.data, xx s.count);
}

sha1_process_byte :: (using sha1: *SHA1, octet: u8) {
    block[block_byte_index] = octet;
    block_byte_index += 1;
    byte_count += 1;
    if block_byte_index == 64 {
        block_byte_index = 0;
        sha1_process_block(sha1);
    }
}

sha1_process_block :: (sha1: *SHA1, start: *void, end: *void) {
    begin  := start.(*u8);
    finish := end.(*u8);
    while begin != finish {
        sha1_process_byte(sha1, begin.*);
        begin += 1;
    }
}

sha1_process_bytes :: (sha1: *SHA1, data: *void, len: u64) {
    block := data.(*u8);
    sha1_process_block(sha1, block, block + len);
}

sha1_get_digest_string :: (sha1: *SHA1) -> string {
    digest := sha1_get_digest(sha1);
    sb: String_Builder;
    for digest {
        print_to_builder(*sb, "%", formatInt(it, base = 16, minimum_digits = 8));
    }
    return builder_to_string(*sb);
}

sha1_get_digest :: (sha1: *SHA1) -> digest32 {
    bit_count: u64 = sha1.byte_count * 8;
    sha1_process_byte(sha1, 0x80);
    if sha1.block_byte_index > 56 {
        while sha1.block_byte_index != 0 {
            sha1_process_byte(sha1, 0);
        }
        while sha1.block_byte_index < 56 {
            sha1_process_byte(sha1, 0);
        }
    } else {
        while sha1.block_byte_index < 56 {
            sha1_process_byte(sha1, 0);
        }
    }
    sha1_process_byte(sha1, 0);
    sha1_process_byte(sha1, 0);
    sha1_process_byte(sha1, 0);
    sha1_process_byte(sha1, 0);
    sha1_process_byte(sha1, ((bit_count>>24) & 0xFF).(u8));
    sha1_process_byte(sha1, ((bit_count>>16) & 0xFF).(u8));
    sha1_process_byte(sha1, ((bit_count>>8 ) & 0xFF).(u8));
    sha1_process_byte(sha1, ((bit_count)     & 0xFF).(u8));

    return sha1.digest;
}

sha1_get_digest_bytes :: (sha1: *SHA1) -> digest8 {
    d32 := sha1_get_digest(sha1);
    di := 0;
    digest: digest8;
    digest[di] = ((d32[0] >> 24) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[0] >> 16) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[0] >> 8) & 0xFF).(u8);  di += 1;
    digest[di] = ((d32[0]) & 0xFF).(u8);       di += 1;

    digest[di] = ((d32[1] >> 24) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[1] >> 16) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[1] >> 8) & 0xFF).(u8);  di += 1;
    digest[di] = ((d32[1]) & 0xFF).(u8);       di += 1;

    digest[di] = ((d32[2] >> 24) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[2] >> 16) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[2] >> 8) & 0xFF).(u8);  di += 1;
    digest[di] = ((d32[2]) & 0xFF).(u8);       di += 1;

    digest[di] = ((d32[3] >> 24) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[3] >> 16) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[3] >> 8) & 0xFF).(u8);  di += 1;
    digest[di] = ((d32[3]) & 0xFF).(u8);       di += 1;

    digest[di] = ((d32[4] >> 24) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[4] >> 16) & 0xFF).(u8); di += 1;
    digest[di] = ((d32[4] >> 8) & 0xFF).(u8);  di += 1;
    digest[di] = ((d32[4]) & 0xFF).(u8);       di += 1;
    return digest;
}

#scope_file

sha1_left_rotate :: (value: u32, count: u64) -> u32 {
    return (value << count) ^ (value >> (32-count));
}

sha1_process_block :: (using sha1: *SHA1) {
    w: [80]u32;
    for i: 0..15 {
        w[i]  = (block[i*4 + 0].(u32) << 24);
        w[i] |= (block[i*4 + 1].(u32) << 16);
        w[i] |= (block[i*4 + 2].(u32) << 8);
        w[i] |= (block[i*4 + 3].(u32));
    }
    for i: 16..79 {
        w[i] = sha1_left_rotate((w[i-3] ^ w[i-8] ^ w[i-14] ^ w[i-16]), 1);
    }

    a := digest[0];
    b := digest[1];
    c := digest[2];
    d := digest[3];
    e := digest[4];

    for i: 0..79 {
        f: u32 = 0;
        k: u32 = 0;

        if (i<20) {
            f = (b & c) | (~b & d);
            k = 0x5A827999;
        } else if (i<40) {
            f = b ^ c ^ d;
            k = 0x6ED9EBA1;
        } else if (i<60) {
            f = (b & c) | (b & d) | (c & d);
            k = 0x8F1BBCDC;
        } else {
            f = b ^ c ^ d;
            k = 0xCA62C1D6;
        }
        temp := sha1_left_rotate(a, 5) + f + e + k + w[i];
        e = d;
        d = c;
        c = sha1_left_rotate(b, 30);
        b = a;
        a = temp;
    }

    digest[0] += a;
    digest[1] += b;
    digest[2] += c;
    digest[3] += d;
    digest[4] += e;
}

#run {
    sha1: SHA1;
    sha1_reset(*sha1);
    sha1_process_string(*sha1, "hello");
    assert(sha1_get_digest_string(*sha1) == "aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d");

    sha1_reset(*sha1);
    sha1_process_string(*sha1, "");
    assert(sha1_get_digest_string(*sha1) == "da39a3ee5e6b4b0d3255bfef95601890afd80709");

    sha1_reset(*sha1);
    sha1_process_string(*sha1, "the quick brown fox jumps over the lazy dog"); // I know it's for fonts, it's just whatever came to my head first - rexim
    assert(sha1_get_digest_string(*sha1) == "16312751ef9307c3fd1afbcb993cdc80464ba0f1");
}

