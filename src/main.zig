const std = @import("std");
const CPU = @import("chip8.zig");
const Io = std.Io;
const process = std.process;

const sdl = @cImport({
    @cInclude("SDL2/SDL.h");
});

pub fn println(msg: []const u8) void {
    std.debug.print("{s}\n", .{msg});
}

var window: ?*sdl.SDL_Window = null;
var renderer: ?*sdl.SDL_Renderer = null;
var texture: ?*sdl.SDL_Texture = null;

var cpu: *CPU = undefined;

pub fn create_window() void {
    window = sdl.SDL_CreateWindow("CHIP-8z", sdl.SDL_WINDOWPOS_CENTERED, sdl.SDL_WINDOWPOS_CENTERED, 1024, 512, 0);
    if (window == null) {
        @panic("SDL Window Creation Failed!");
    }
}

const keymap: [16]c_int = [_]c_int{
    sdl.SDL_SCANCODE_X,
    sdl.SDL_SCANCODE_1,
    sdl.SDL_SCANCODE_2,
    sdl.SDL_SCANCODE_3,
    sdl.SDL_SCANCODE_Q,
    sdl.SDL_SCANCODE_W,
    sdl.SDL_SCANCODE_E,
    sdl.SDL_SCANCODE_A,
    sdl.SDL_SCANCODE_S,
    sdl.SDL_SCANCODE_D,
    sdl.SDL_SCANCODE_Z,
    sdl.SDL_SCANCODE_C,
    sdl.SDL_SCANCODE_4,
    sdl.SDL_SCANCODE_R,
    sdl.SDL_SCANCODE_F,
    sdl.SDL_SCANCODE_V,
};

pub fn init_fn() void {
    println("CHIP-8z Started!");
    println("Initializing SDL!");

    if (sdl.SDL_Init(sdl.SDL_INIT_EVERYTHING) < 0) {
        @panic("SDL Initialization Failed!");
    }

    create_window();

    // Okay let's setup some basic rendering
    renderer = sdl.SDL_CreateRenderer(window, -1, 0);

    if (renderer == null) {
        const err = sdl.SDL_GetError();
        std.debug.print("{s}\n", .{err});

        @panic("SDL Renderer Initialization Failed!");
    }

    texture = sdl.SDL_CreateTexture(renderer, sdl.SDL_PIXELFORMAT_RGBA8888, sdl.SDL_TEXTUREACCESS_STREAMING, 64, 32);
    if (texture == null) {
        @panic("SDL Texture Creation Failed!");
    }
}

pub fn deinit() void {
    sdl.SDL_DestroyWindow(window);
    window = null;

    println("Quitting SDL!");
    sdl.SDL_Quit();
    println("CHIP-8z Exitting!");
}

// *CPU yo la cree
pub fn loadROM(filename: []const u8, system: *CPU, io: std.Io) !void {
    const cwd = std.Io.Dir.cwd();
    var inputFile = try cwd.openFile(io, filename, .{ .mode = .read_only });
    defer inputFile.close(io);

    println("Loading ROM!"); // Mi funcion
    const size = (try inputFile.stat(io)).size;
    std.debug.print("ROM File Size {}\n", .{size});

    var read_buf: [4096]u8 = undefined;
    var file_reader = inputFile.reader(io, &read_buf);
    const reader = &file_reader.interface;

    var i: usize = 0;
    while (i < size) : (i += 1) {
        system.memory[i + 0x200] = try reader.takeByte();
    }

    println("Loading ROM Succeeded!"); // Mi funcion
}

pub fn buildTexture(system: *CPU) void {
    var bytes: ?[*]u32 = null;
    var pitch: c_int = 0;
    // _ = sdl.SDL_LockTexture(texture, null, @ptrCast([*c]?*anyopaque, &bytes), &pitch);
    _ = sdl.SDL_LockTexture(texture, null, @as([*c]?*anyopaque, @ptrCast(&bytes)), &pitch);

    var y: usize = 0;
    while (y < 32) : (y += 1) {
        var x: usize = 0;
        while (x < 64) : (x += 1) {
            bytes.?[y * 64 + x] = if (system.graphics[y * 64 + x] == 1) 0xFFFFFFFF else 0x000000FF;
        }
    }
    sdl.SDL_UnlockTexture(texture);
}

pub fn main(init: std.process.Init) !void {
    // const slow_factor = 1;
    // This is appropriate for anything that lives as long as the process.
    const arena_init: std.mem.Allocator = init.arena.allocator();

    var filename: [:0]const u8 = undefined;
    // Accessing command line arguments:
    const args = try init.minimal.args.toSlice(arena_init);

    if (args.len == 0) {
        // @panic("Faltan los argumentos!");
        return;
    }

    for (args) |arg| {
        std.log.info("arg: {s}", .{arg});
        filename = arg;
    }

    //
    //
    var threaded_io: std.Io.Threaded = .init_single_threaded;
    defer threaded_io.deinit();
    const io = threaded_io.io();

    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    init_fn();
    defer deinit();

    cpu = try allocator.create(CPU);
    try cpu.init();

    // Load a ROM
    try loadROM(filename, cpu, io);

    var keep_open = true;
    while (keep_open) {
        try cpu.cycle();

        var e: sdl.SDL_Event = undefined;
        while (sdl.SDL_PollEvent(&e) > 0) {
            switch (e.type) {
                sdl.SDL_QUIT => keep_open = false,
                sdl.SDL_KEYDOWN => {
                    if (e.key.keysym.scancode == sdl.SDL_SCANCODE_ESCAPE) {
                        keep_open = false;
                    }

                    var i: usize = 0;
                    while (i < 16) : (i += 1) {
                        if (e.key.keysym.scancode == keymap[i]) {
                            cpu.keys[i] = 1;
                        }
                    }
                },
                sdl.SDL_KEYUP => {
                    var i: usize = 0;
                    while (i < 16) : (i += 1) {
                        if (e.key.keysym.scancode == keymap[i]) {
                            cpu.keys[i] = 0;
                        }
                    }
                },
                else => {},
            }
        }
        _ = sdl.SDL_RenderClear(renderer);

        buildTexture(cpu);

        var dest = sdl.SDL_Rect{ .x = 0, .y = 0, .w = 1024, .h = 512 };
        _ = sdl.SDL_RenderCopy(renderer, texture, null, &dest);
        _ = sdl.SDL_RenderPresent(renderer);

        // try io.sleep(.fromNanoseconds(16), .awake);
        try io.sleep(.fromMilliseconds(16), .awake);
        // try io.sleep(.fromSeconds(16), .awake);
    }
}
