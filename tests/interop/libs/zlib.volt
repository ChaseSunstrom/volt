// zlib, as installed (zlib.h; link with -lz): a round trip through deflateInit (a macro calling
// deflateInit_ with ZLIB_VERSION and sizeof(z_stream)), and compress and uncompress
use std::io;
use { "zlib.h" } as z;

fn main() -> void {
    val text = "volt volt volt volt volt volt volt volt";
    var packed: u8[200] = {};
    var s: z::z_stream = {};
    std::println("{}", z::deflateInit(&s, z::Z_BEST_COMPRESSION) == z::Z_OK);
    s.next_in = text.ptr as u8*;
    s.avail_in = @cast<u32>(text.len);
    s.next_out = &packed[0];
    s.avail_out = @cast<u32>(packed.len);
    std::println("{}", z::deflate(&s, z::Z_FINISH) == z::Z_STREAM_END);
    z::deflateEnd(&s);
    std::println("{} {}", s.total_out < text.len, s.total_in);
    var back: u8[200] = {};
    var n: z::uLongf = back.len;
    std::println("{}", z::uncompress(&back[0], &n, &packed[0], s.total_out) == z::Z_OK);
    val out = back[0..n as usize];
    std::println("{} {}", @cast<str>(out), z::crc32(0, &back[0], @cast<u32>(n)) == z::crc32(0, text.ptr as u8*, @cast<u32>(text.len)));
    std::println("{}", z::uncompress(&back[0], &n, text.ptr as u8*, 5) == z::Z_DATA_ERROR);
}
