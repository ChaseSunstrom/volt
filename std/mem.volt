// std::mem: allocators, box<T> (an owning pointer) and memory errors.
// (Part of package std: the package loader wraps every file in `namespace std`.)

namespace mem {
    // an allocation that failed
    public error mem_error {
        OUT_OF_MEMORY // malloc or realloc returned null
    }

    // libc, through the runtime prelude (so user extern decls of malloc never clash)
    @attributes([@intrinsic("volt_rt_malloc")])
    fn c_malloc(size: usize) -> void*;
    @attributes([@intrinsic("volt_rt_realloc")])
    fn c_realloc(ptr: void*, size: usize) -> void*;
    @attributes([@intrinsic("volt_rt_free")])
    fn c_free(ptr: void*) -> void;
    // n bytes from s to d, which don't overlap (bare metal has its own memcpy in std::bare)
    @attributes([@intrinsic("volt_memcpy")])
    fn c_memcpy(d: void*, s: void*, n: usize) -> void*;
    // std::thread's, bound again here: every program loads std::mem, and few need the rest of that file
    @attributes([@intrinsic("volt_rt_atomic_cas32")])
    fn cas32(p: i32&, expected: i32, desired: i32) -> bool;
    @attributes([@intrinsic("volt_rt_atomic_swap32")])
    fn swap32(p: i32&, v: i32) -> i32;
    @attributes([@intrinsic("volt_rt_wait")])
    fn rt_wait(word: i32&, expected: i32) -> void;
    @attributes([@intrinsic("volt_rt_wake")])
    fn rt_wake(word: i32&, all: bool) -> void;

    // What everything in std that owns memory allocates through: box, vec, string, map, set, deque,
    // heap, sorted_map, shared, channel, and the functions that return such values. A failed malloc or
    // realloc returns OUT_OF_MEMORY. Like Zig's, the caller says how big a block is when it resizes or
    // frees it, so an allocator needn't remember.
    public trait allocator {
        // room for count T's, aligned for T
        <T: type> fn malloc(this, count: usize = 1) -> mem_error!(T*);
        // ptr's block, which holds old T's, resized to count T's (it may move; the first min(old,
        // count) T's come along)
        <T: type> fn realloc(this, ptr: T*, old: usize, count: usize) -> mem_error!(T*);
        // give back ptr's block, which holds count T's
        <T: type> fn free(this, ptr: T*, count: usize = 1) -> void;
    }

    // The C library's memory, with two layers on top. Release builds take blocks of up to SMALL_MAX
    // bytes from per-thread free lists, one per 16-byte size class, cut from SMALL_CHUNK-byte chunks:
    // a box costs a load and a store instead of a trip through malloc (the size class is known when
    // the type is). Debug builds put each block's size in front of it and check every free and
    // realloc against it, so a caller that gives back a different size (which would corrupt a free
    // list) stops right there. On bare metal (no OS) it's the heap's allocator as is, since a chunk can
    // be more memory than the board has. Empty, so a box using it is just a pointer.
    // A block goes on the list of the thread that frees it, wherever it came from. So that one thread
    // can free what another allocates for as long as it likes, a thread keeps two lists of SMALL_CHUNK
    // bytes at most for each size; more than that, and all of them when it ends, go where any thread can
    // take them. None of it is handed back to the system: a program keeps what it had at its peak.
    public struct default_allocator;

    val SMALL_MAX: usize = 256;
    val SMALL_CHUNK: usize = 65536;
    val HEADER: usize = 16; // debug builds: the block's size, keeping 16-byte alignment

    // each size class's free list on this thread: the first block's address (0: empty). A free block
    // holds the next one's, then how many bytes the list has from this block on. Class c holds c *
    // 16-byte blocks, 1 to 16 (0 is never used: n bytes are class (n + 15) / 16, which doesn't wrap at
    // n = 0 the way (n - 1) / 16 would. gcc copies paths it never runs, a size of 0 among them, and a
    // wrapped class there is a thread-local offset too big for the instruction: the link fails)
    @attributes([@thread_local])
    var small_free: usize[17];

    // a second list, full or 0: taken from when small_free is empty, and what a full small_free
    // becomes. With two, a thread that frees and allocates around that point doesn't go to
    // small_shared every time
    @attributes([@thread_local])
    var small_spare: usize[17];

    // each class's lists that no thread holds, for any to take. A list's first block holds the next
    // list where its byte count was
    var small_shared: usize[17];
    var small_lock: i32 = 0; // for small_shared: 0 free, 1 held, 2 held and someone may be waiting

    // n bytes' size class
    fn class_of(n: usize) -> usize {
        return (n + 15) / 16;
    }

    // a block of size class c: this thread's next free one, or a new chunk's first
    fn small_alloc(c: usize) -> mem_error!(void*) {
        val head = small_free[c];
        if (head != 0) {
            small_free[c] = *@cast<usize*>(head);
            return @cast<void*>(head);
        }
        return try small_refill(c);
    }

    // class c's list is empty: the spare one, one from small_shared or a new chunk cut into blocks, the
    // first block returned (out of line, so what's inlined into callers is just the pop above)
    @attributes([@noinline])
    fn small_refill(c: usize) -> mem_error!(void*) {
        var list = small_spare[c];
        small_spare[c] = 0;
        if (list == 0) {
            lock_shared();
            list = small_shared[c];
            if (list != 0) {
                small_shared[c] = *second_word(list);
            }
            unlock_shared();
        }
        if (list != 0) {
            small_free[c] = *@cast<usize*>(list);
            return @cast<void*>(list);
        }
        val size = c * 16;
        val chunk = @cast<usize>(c_malloc(SMALL_CHUNK) ?? return mem_error::OUT_OF_MEMORY);
        // the first block is this one; the rest go on the list, in address order
        var next: usize = 0;
        var left: usize = 0;
        var i = SMALL_CHUNK / size - 1;
        while (i > 0) {
            val b = chunk + i * size;
            *@cast<usize*>(b) = next;
            left += size;
            *second_word(b) = left;
            next = b;
            i -= 1;
        }
        small_free[c] = next;
        return @cast<void*>(chunk);
    }

    fn small_put(p: void*, c: usize) -> void {
        val b = @cast<usize>(p);
        if (b == 0) {
            return;
        }
        val head = small_free[c];
        var held = c * 16;
        if (head != 0) {
            held += *second_word(head);
            if (held > SMALL_CHUNK) {
                small_full(b, c);
                return;
            }
        }
        *@cast<usize*>(b) = head;
        *second_word(b) = held;
        small_free[c] = b;
    }

    // class c's list is as long as they get: it's the spare one now, and b starts another
    @attributes([@noinline])
    fn small_full(b: usize, c: usize) -> void {
        small_share(small_spare[c], c);
        small_spare[c] = small_free[c];
        *@cast<usize*>(b) = 0;
        *second_word(b) = c * 16;
        small_free[c] = b;
    }

    // a list (0: none) for any thread to take
    fn small_share(list: usize, c: usize) -> void {
        if (list == 0) {
            return;
        }
        lock_shared();
        *second_word(list) = small_shared[c];
        small_shared[c] = list;
        unlock_shared();
    }

    // this thread is about to end (std::thread's call this): its lists are for the others now
    fn thread_done() -> void {
        comptime if (@cfg("release") && @cfg("hosted")) {
            for (c) in 1..small_free.len {
                small_share(small_free[c], c);
                small_share(small_spare[c], c);
                small_free[c] = 0;
                small_spare[c] = 0;
            }
        }
    }

    // where a free block has its second word
    fn second_word(b: usize) -> usize* {
        return @cast<usize*>(b + @sizeof(usize));
    }

    fn lock_shared() -> void {
        if (cas32(&small_lock, 0, 1)) {
            return;
        }
        while (swap32(&small_lock, 2) != 0) {
            rt_wait(&small_lock, 2);
        }
    }

    fn unlock_shared() -> void {
        if (swap32(&small_lock, 0) == 2) {
            rt_wake(&small_lock, false);
        }
    }

    // n bytes of T's go in the small blocks
    <T: type>
    fn is_small(n: usize) -> bool {
        return n != 0 && n <= SMALL_MAX && @alignof(T) <= malloc_align();
    }

    // realloc to, from or within the small blocks: the same class needs nothing, anything else a new
    // block. Out of line: growing is rare, and inlined into a push loop it takes the loop's registers
    // (vec_grow was 5-8% slower)
    @attributes([@noinline])
    <T: type>
    fn small_realloc(ptr: T*, old: usize, count: usize) -> mem_error!(T*) {
        val a: default_allocator = {};
        val was = old * @sizeof(T);
        val now = count * @sizeof(T);
        if (is_small<T>(was) && is_small<T>(now) && class_of(was) == class_of(now)) {
            return ptr;
        }
        val p = try a.malloc<T>(count);
        var keep = was;
        if (now < keep) {
            keep = now;
        }
        val from = @slice(@cast<u8*>(ptr), keep);
        val to = @slice(@cast<u8*>(p), keep);
        for (b, i) in from {
            to[i] = b;
        }
        a.free<T>(ptr, old);
        return p;
    }

    // debug builds: the size a block was allocated with (in its header), checked against what the
    // caller says
    fn checked_header(ptr: void*, n: usize) -> void* {
        val h = @cast<usize>(ptr) - HEADER;
        if (*@cast<usize*>(h) != n) {
            @panic("a block was given back with a different size than it was allocated with");
        }
        return @cast<void*>(h);
    }

    // what C's malloc promises to align a block to: 16 bytes, but 8 on 32-bit systems
    fn malloc_align() -> usize {
        comptime if (@cfg("hosted") && @cfg("pointer_bits", "32")) {
            return 8;
        } else {
            return 16;
        }
    }

    // T's aligned past that (an @align struct; on 32-bit systems an f128 or a vector): the alignment
    // and two words more, the block at the first multiple of the alignment past those words, malloc's
    // pointer in the word before it and the size in the one before that (checked when it's given
    // back). The same in every build, hosted or bare
    <T: type>
    fn over_malloc(n: usize) -> mem_error!(T*) {
        val al = @alignof(T);
        val w = @sizeof(usize);
        if (n > (@cast<usize>(0) -% 1) - al - w) {
            return mem_error::OUT_OF_MEMORY;
        }
        val raw = @cast<usize>(c_malloc(n + al + w) ?? return mem_error::OUT_OF_MEMORY);
        // past raw + w, and a multiple of w (as raw is), so at least two words in
        val p = raw + w + al - (raw + w + al) % al;
        *@cast<usize*>(p - w) = raw;
        *@cast<usize*>(p - 2 * w) = n;
        return @cast<T*>(p);
    }

    <T: type>
    fn over_free(ptr: T*, n: usize) -> void {
        val w = @sizeof(usize);
        val p = @cast<usize>(ptr);
        if (*@cast<usize*>(p - 2 * w) != n) {
            @panic("a block was given back with a different size than it was allocated with");
        }
        c_free(@cast<void*>(*@cast<usize*>(p - w)));
    }

    <T: type>
    fn over_realloc(ptr: T*, was: usize, now: usize) -> mem_error!(T*) {
        val p = try over_malloc<T>(now);
        var keep = was;
        if (now < keep) {
            keep = now;
        }
        c_memcpy(p as void*, ptr as void*, keep);
        over_free<T>(ptr, was);
        return p;
    }

    attach allocator -> default_allocator {
        <T: type> fn malloc(this, count: usize = 1) -> mem_error!(T*) {
            val n = try bytes<T>(count);
            if (@alignof(T) > malloc_align()) { // (at run time: a C struct has no compile-time layout)
                return try over_malloc<T>(n);
            }
            comptime if (@cfg("release") && @cfg("hosted")) {
                if (is_small<T>(n)) {
                    return @cast<T*>(try small_alloc(class_of(n)));
                }
                val raw = c_malloc(at_least_one(n)) ?? return mem_error::OUT_OF_MEMORY;
                return @cast<T*>(raw);
            } else {
                val raw = c_malloc(n + HEADER) ?? return mem_error::OUT_OF_MEMORY;
                *@cast<usize*>(raw) = n;
                return @cast<T*>(@cast<usize>(raw) + HEADER);
            }
        }
        <T: type> fn realloc(this, ptr: T*, old: usize, count: usize) -> mem_error!(T*) {
            val was = old * @sizeof(T);
            val now = try bytes<T>(count);
            if (@alignof(T) > malloc_align()) {
                return try over_realloc<T>(ptr, was, now);
            }
            comptime if (@cfg("release") && @cfg("hosted")) {
                if (is_small<T>(was) || is_small<T>(now)) {
                    return try small_realloc<T>(ptr, old, count);
                }
                val raw = c_realloc(ptr as void*, at_least_one(now)) ?? return mem_error::OUT_OF_MEMORY;
                return @cast<T*>(raw);
            } else {
                val h = checked_header(ptr as void*, was);
                val raw = c_realloc(h, now + HEADER) ?? return mem_error::OUT_OF_MEMORY;
                *@cast<usize*>(raw) = now;
                return @cast<T*>(@cast<usize>(raw) + HEADER);
            }
        }
        <T: type> fn free(this, ptr: T*, count: usize = 1) -> void {
            if (@cast<usize>(ptr) == 0) {
                return;
            }
            val n = count * @sizeof(T);
            if (@alignof(T) > malloc_align()) {
                over_free<T>(ptr, n);
                return;
            }
            comptime if (@cfg("release") && @cfg("hosted")) {
                if (is_small<T>(n)) {
                    small_put(ptr as void*, class_of(n));
                    return;
                }
                c_free(ptr as void*);
            } else {
                c_free(checked_header(ptr as void*, n));
            }
        }
    }

    // count T's in bytes, or OUT_OF_MEMORY past half the address space (no block is that big, and what
    // is added to a size below that, a header or an alignment, can't wrap around)
    <T: type>
    fn bytes(count: usize) -> mem_error!usize {
        if (@sizeof(T) != 0 && count > (@cast<usize>(0) -% 1) / 2 / @sizeof(T)) {
            return mem_error::OUT_OF_MEMORY;
        }
        return count * @sizeof(T);
    }

    // what to ask C for when n bytes are wanted: C may answer malloc(0) with null, and realloc(p, 0)
    // may free p and give null, which both read as out of memory (n is 0 for a type that holds nothing)
    fn at_least_one(n: usize) -> usize {
        return if (n == 0) 1 else n;
    }

    // where a block of size bytes aligned to align starts, at or after offset end of the bytes at base
    fn align_up(base: usize, end: usize, align: usize) -> usize {
        val at = base + end;
        return end + (align - at % align) % align;
    }

    // move the first n T's from one block to another
    <T: type>
    fn move_items(from: T*, to: T*, n: usize) -> void {
        val src = @slice(from, n);
        val dst = @slice(to, n);
        for (i) in 0..n {
            @write(&dst[i], @read(&src[i]));
        }
    }

    // ---------- a fixed buffer ----------

    // Memory from a buffer the program owns (an array on the stack, a global, anything): no heap at
    // all. Blocks are handed out front to back; freeing or resizing the last one gives its room back,
    // other frees keep theirs until reset. Allocate through allocator(); the buffer has to outlive
    // everything allocated from it.
    public struct fixed_buffer {
        buf: u8[..];      // the memory
        end: usize = 0;   // bytes in use: the front of buf
        last: usize = 0;  // where the last block starts
    }

    // the allocator for a fixed_buffer (a pointer to it, so every container using it shares its state)
    public struct fixed_buffer_allocator {
        fb: fixed_buffer* = null;
    }

    attach allocator -> fixed_buffer_allocator {
        <T: type> fn malloc(this, count: usize = 1) -> mem_error!(T*) {
            val fb = this.fb;
            val size = try bytes<T>(count);
            val base = @cast<usize>(fb->buf.ptr);
            val start = align_up(base, fb->end, @alignof(T));
            if (start > fb->buf.len || size > fb->buf.len - start) {
                return mem_error::OUT_OF_MEMORY;
            }
            fb->last = start;
            fb->end = start + size;
            return @cast<T*>(base + start);
        }
        <T: type> fn realloc(this, ptr: T*, old: usize, count: usize) -> mem_error!(T*) {
            val fb = this.fb;
            val size = try bytes<T>(count);
            val at = @cast<usize>(ptr) - @cast<usize>(fb->buf.ptr);
            // the last block grows or shrinks where it is
            if (at == fb->last && at + old * @sizeof(T) == fb->end) {
                if (size > fb->buf.len - at) {
                    return mem_error::OUT_OF_MEMORY;
                }
                fb->end = at + size;
                return ptr;
            }
            if (count <= old) {
                return ptr;
            }
            val fresh: T* = try this.malloc<T>(count);
            move_items<T>(ptr, fresh, old);
            return fresh;
        }
        <T: type> fn free(this, ptr: T*, count: usize = 1) -> void {
            val fb = this.fb;
            val at = @cast<usize>(ptr) - @cast<usize>(fb->buf.ptr);
            if (at == fb->last && at + count * @sizeof(T) == fb->end) {
                fb->end = at;
            }
        }
    }

    // ---------- an arena ----------

    // a chunk of an arena's memory, followed by its size bytes
    struct arena_chunk {
        next: arena_chunk* = null; // the chunk before it
        size: usize = 0;
    }

    // Memory that goes all at once: blocks come from chunks taken from backing, frees do nothing
    // (except for the last block, whose room comes back), and deleting or resetting the arena gives
    // every chunk back. Allocate through allocator(); the arena has to outlive what's allocated from it.
    // (send, not sync: it hands out memory without a lock)
    <B: allocator = default_allocator>
    @attributes([@send, @not_sync])
    public struct arena {
        backing: B = {};             // where the chunks come from
        head: arena_chunk* = null;   // the newest chunk
        end: usize = 0;              // bytes in use in head
        last: usize = 0;             // where the last block in head starts
        total: usize = 0;            // bytes handed out, all chunks
    }

    // the allocator for an arena (a pointer to it, so every container using it shares its state)
    <B: allocator = default_allocator>
    public struct arena_allocator {
        a: arena<B>* = null;
    }

    <B: allocator>
    attach allocator -> arena_allocator<B> {
        <T: type> fn malloc(this, count: usize = 1) -> mem_error!(T*) {
            val a = this.a;
            val size = try bytes<T>(count);
            if (a->head != null) {
                val base = @cast<usize>(a->head) + @sizeof(arena_chunk);
                val start = align_up(base, a->end, @alignof(T));
                if (start <= a->head->size && size <= a->head->size - start) {
                    a->last = start;
                    a->end = start + size;
                    a->total += size;
                    return @cast<T*>(base + start);
                }
            }
            // a new chunk: at least 4 KiB, double the last, and room for this block however it aligns
            if (size > (@cast<usize>(0) -% 1) / 4) {
                return mem_error::OUT_OF_MEMORY;
            }
            var want: usize = 4096;
            if (a->head != null && a->head->size * 2 > want) {
                want = a->head->size * 2;
            }
            if (size + @alignof(T) > want) {
                want = size + @alignof(T);
            }
            val raw: u8* = try a->backing.malloc<u8>(@sizeof(arena_chunk) + want);
            val c = @cast<arena_chunk*>(raw);
            @write(c, { next: a->head, size: want });
            a->head = c;
            a->end = 0;
            val base = @cast<usize>(c) + @sizeof(arena_chunk);
            val start = align_up(base, 0, @alignof(T));
            a->last = start;
            a->end = start + size;
            a->total += size;
            return @cast<T*>(base + start);
        }
        <T: type> fn realloc(this, ptr: T*, old: usize, count: usize) -> mem_error!(T*) {
            val a = this.a;
            val size = try bytes<T>(count);
            if (a->head != null && @cast<usize>(ptr) >= @cast<usize>(a->head) + @sizeof(arena_chunk)) {
                val at = @cast<usize>(ptr) - (@cast<usize>(a->head) + @sizeof(arena_chunk));
                // the last block grows or shrinks where it is, when its chunk has room
                if (at == a->last && at + old * @sizeof(T) == a->end && size <= a->head->size - at) {
                    a->total = a->total - old * @sizeof(T) + size;
                    a->end = at + size;
                    return ptr;
                }
            }
            if (count <= old) {
                return ptr;
            }
            val fresh: T* = try this.malloc<T>(count);
            move_items<T>(ptr, fresh, old);
            return fresh;
        }
        <T: type> fn free(this, ptr: T*, count: usize = 1) -> void {
            val a = this.a;
            if (a->head == null) {
                return;
            }
            val base = @cast<usize>(a->head) + @sizeof(arena_chunk);
            if (@cast<usize>(ptr) >= base && @cast<usize>(ptr) - base == a->last && a->last + count * @sizeof(T) == a->end) {
                a->total -= count * @sizeof(T);
                a->end = a->last;
            }
        }
    }

    // ---------- a failing allocator ----------

    // For testing what happens when memory runs out: the next left allocations (or resizes) come from
    // backing, and every one after them fails. Allocate through allocator().
    <B: allocator = default_allocator>
    public struct failing {
        left: i64 = 0;   // allocations still allowed
        backing: B = {}; // where those come from
    }

    // the allocator for a failing (a pointer to it, so every container using it shares the count)
    <B: allocator = default_allocator>
    public struct failing_allocator {
        f: failing<B>* = null;
    }

    <B: allocator>
    attach allocator -> failing_allocator<B> {
        <T: type> fn malloc(this, count: usize = 1) -> mem_error!(T*) {
            val f = this.f;
            if (f->left <= 0) {
                return mem_error::OUT_OF_MEMORY;
            }
            f->left -= 1;
            return f->backing.malloc<T>(count);
        }
        <T: type> fn realloc(this, ptr: T*, old: usize, count: usize) -> mem_error!(T*) {
            val f = this.f;
            if (f->left <= 0) {
                return mem_error::OUT_OF_MEMORY;
            }
            f->left -= 1;
            return f->backing.realloc<T>(ptr, old, count);
        }
        <T: type> fn free(this, ptr: T*, count: usize = 1) -> void {
            this.f->backing.free<T>(ptr, count);
        }
    }

    // the owned pointer. keeps its allocator, so it frees with the one that allocated.
    // @owns("ptr"): box is used like a T&, and when it goes out of scope *ptr is deleted first,
    // then box's own delete (below) frees the memory. Any library can make such a type
    <T: type, Allocator: allocator = default_allocator>
    @attributes([@owns("ptr"), @send, @sync])
    public struct box {
        ptr: T*; // raw: the memory the box owns
        allocator: Allocator; // what frees ptr
    }
}

// T::new(value) / T::new(value, allocator): a box holding value
<T: type, Allocator: std::mem::allocator = std::mem::default_allocator>
public attach fn new(static this: T, value: T, allocator: Allocator = {}) -> std::mem::mem_error!std::mem::box<T, Allocator> {
    val p: T* = try allocator.malloc<T>();
    @write(p, move value); // p is fresh memory: nothing there to delete
    return { ptr: p, allocator: move allocator };
}

// frees a box's memory; runs automatically after *ptr is deleted
<T: type, Allocator: std::mem::allocator>
public attach fn delete(this: std::mem::box<T, Allocator>&) -> void {
    this.allocator.free<T>(this.ptr);
}

// copy of a box: a new allocation from the same kind of allocator holding a copy of *ptr
<T: type, Allocator: std::mem::allocator>
public attach fn copy(this: std::mem::box<T, Allocator>&) -> std::mem::box<T, Allocator> {
    val p: T* = this.allocator.malloc<T>() catch @panic("out of memory");
    @write(p, copy *this.ptr);
    return { ptr: p, allocator: copy this.allocator };
}

// the allocator handing out the buffer's memory
public attach fn allocator(this: std::mem::fixed_buffer&) -> std::mem::fixed_buffer_allocator {
    return { fb: this };
}

// bytes in use (including any padding for alignment)
public attach fn used(this: std::mem::fixed_buffer&) -> usize {
    return this.end;
}

// forget every block: the whole buffer is free again (what was allocated must not be used after)
public attach fn reset(this: std::mem::fixed_buffer&) -> void {
    this.end = 0;
    this.last = 0;
}

// the allocator handing out the arena's memory
<B: std::mem::allocator>
public attach fn allocator(this: std::mem::arena<B>&) -> std::mem::arena_allocator<B> {
    return { a: this };
}

// bytes handed out and not given back
<B: std::mem::allocator>
public attach fn used(this: std::mem::arena<B>&) -> usize {
    return this.total;
}

// give every chunk back: what was allocated must not be used after
<B: std::mem::allocator>
public attach fn reset(this: std::mem::arena<B>&) -> void {
    while (this.head != null) {
        val c = this.head;
        this.head = c->next;
        this.backing.free<u8>(@cast<u8*>(c), @sizeof(std::mem::arena_chunk) + c->size);
    }
    this.end = 0;
    this.last = 0;
    this.total = 0;
}

<B: std::mem::allocator>
public attach fn delete(this: std::mem::arena<B>&) -> void {
    this.reset();
}

// the allocator that counts down its allocations
<B: std::mem::allocator>
public attach fn allocator(this: std::mem::failing<B>&) -> std::mem::failing_allocator<B> {
    return { f: this };
}
