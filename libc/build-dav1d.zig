const std = @import("std");
const nasm_build = @import("build-nasm.zig");

const sources = [_][]const u8{
    "src/cdf.c",            "src/cpu.c",       "src/ctx.c",          "src/data.c",
    "src/decode.c",         "src/dequant_tables.c", "src/getbits.c", "src/intra_edge.c",
    "src/itx_1d.c",         "src/lf_mask.c",   "src/lib.c",          "src/log.c",
    "src/mem.c",            "src/msac.c",      "src/obu.c",          "src/pal.c",
    "src/picture.c",        "src/qm.c",        "src/ref.c",          "src/refmvs.c",
    "src/scan.c",           "src/tables.c",    "src/thread_task.c",  "src/warpmv.c",
    "src/wedge.c",          "src/x86/cpu.c",
};

const bitdepth_sources = [_][]const u8{
    "src/cdef_apply_tmpl.c",    "src/cdef_tmpl.c",            "src/fg_apply_tmpl.c",
    "src/filmgrain_tmpl.c",     "src/ipred_prepare_tmpl.c",   "src/ipred_tmpl.c",
    "src/itx_tmpl.c",           "src/lf_apply_tmpl.c",        "src/loopfilter_tmpl.c",
    "src/looprestoration_tmpl.c", "src/lr_apply_tmpl.c",     "src/mc_tmpl.c",
    "src/recon_tmpl.c",
};

const asm_sources = [_][]const u8{
    "cpuid",                 "lf_mask",               "msac",                  "pal",
    "refmvs",                "itx_avx512",            "cdef_avx2",             "cdef_avx512",
    "itx_avx2",              "cdef_sse",              "itx_sse",               "filmgrain_avx512",
    "ipred_avx512",          "loopfilter_avx512",     "looprestoration_avx512", "mc_avx512",
    "filmgrain_avx2",        "ipred_avx2",            "loopfilter_avx2",       "looprestoration_avx2",
    "mc_avx2",               "filmgrain_sse",         "ipred_sse",             "loopfilter_sse",
    "looprestoration_sse",   "mc_sse",                "cdef16_avx512",         "filmgrain16_avx512",
    "ipred16_avx512",        "itx16_avx512",          "loopfilter16_avx512",   "looprestoration16_avx512",
    "mc16_avx512",           "cdef16_avx2",           "filmgrain16_avx2",      "ipred16_avx2",
    "itx16_avx2",            "loopfilter16_avx2",     "looprestoration16_avx2", "mc16_avx2",
    "cdef16_sse",            "filmgrain16_sse",       "ipred16_sse",           "itx16_sse",
    "loopfilter16_sse",      "looprestoration16_sse", "mc16_sse",
};

const Target = struct {
    out: []const u8,
    query: std.Target.Query,
    nasm_format: []const u8,
};

const targets = [_]Target{
    .{ .out = "windows", .query = .{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .msvc }, .nasm_format = "win64" },
    .{ .out = "linux", .query = .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .gnu }, .nasm_format = "elf64" },
    .{ .out = "macos", .query = .{ .cpu_arch = .x86_64, .os_tag = .macos }, .nasm_format = "macho64" },
};

fn configHeader(b: *std.Build, os: std.Target.Os.Tag) []const u8 {
    const windows = os == .windows;
    const linux = os == .linux;
    const posix = !windows;
    return b.fmt(
        \\#pragma once
        \\#define CONFIG_8BPC 1
        \\#define CONFIG_16BPC 1
        \\#define CONFIG_LOG 0
        \\#define CONFIG_ASM_DEBUG 0
        \\#define HAVE_ASM 1
        \\#define TRIM_DSP_FUNCTIONS 1
        \\#define ENDIANNESS_BIG 0
        \\#define ARCH_X86 1
        \\#define ARCH_X86_64 1
        \\#define ARCH_X86_32 0
        \\#define ARCH_AARCH64 0
        \\#define ARCH_ARM 0
        \\#define ARCH_PPC64LE 0
        \\#define ARCH_RISCV 0
        \\#define ARCH_RV32 0
        \\#define ARCH_RV64 0
        \\#define ARCH_LOONGARCH 0
        \\#define ARCH_LOONGARCH32 0
        \\#define ARCH_LOONGARCH64 0
        \\#define HAVE_C11_GENERIC 1
        \\#define HAVE_SYS_TYPES_H 1
        \\#define HAVE_UNISTD_H {d}
        \\#define HAVE_IO_H {d}
        \\#define HAVE_CLOCK_GETTIME {d}
        \\#define HAVE_SIGACTION {d}
        \\#define HAVE_POSIX_MEMALIGN {d}
        \\#define HAVE_MEMALIGN {d}
        \\#define HAVE_ALIGNED_ALLOC 0
        \\#define HAVE_DLSYM {d}
        \\#define HAVE_GETAUXVAL {d}
        \\#define HAVE_ELF_AUX_INFO 0
        \\#define HAVE_PTHREAD_NP_H 0
        \\#define HAVE_PTHREAD_GETAFFINITY_NP 0
        \\#define HAVE_PTHREAD_SETAFFINITY_NP 0
        \\#define HAVE_PTHREAD_SETNAME_NP 0
        \\#define HAVE_PTHREAD_SET_NAME_NP 0
        \\#define PREFIX {d}
        \\{s}
        \\
    , .{
        @intFromBool(posix),
        @intFromBool(windows),
        @intFromBool(posix),
        @intFromBool(posix),
        @intFromBool(posix),
        @intFromBool(linux),
        @intFromBool(posix),
        @intFromBool(linux),
        @intFromBool(os == .macos),
        if (windows)
            "#define _WIN32_WINNT 0x0601\n#define UNICODE 1\n#define _UNICODE 1\n#define _CRT_DECLARE_NONSTDC_NAMES 1"
        else
            "",
    });
}

fn configAsm(b: *std.Build, os: std.Target.Os.Tag) []const u8 {
    return b.fmt(
        \\%define private_prefix dav1d
        \\%define ARCH_X86_64 1
        \\%define ARCH_X86_32 0
        \\%define PIC 1
        \\%define STACK_ALIGNMENT 16
        \\%define FORCE_VEX_ENCODING 0
        \\{s}
        \\
    , .{if (os == .macos) "%define PREFIX 1" else ""});
}

pub fn build(b: *std.Build) void {
    const nasm = nasm_build.addNasm(b) orelse return;

    for (targets) |t| {
        const os = t.query.os_tag.?;
        const generated = b.addWriteFiles();
        _ = generated.add("config.h", configHeader(b, os));
        _ = generated.add("config.asm", configAsm(b, os));
        _ = generated.add("vcs_version.h", "#define DAV1D_VERSION \"1.5.5\"\n");

        const lib = b.addLibrary(.{
            .name = "dav1d",
            .linkage = .static,
            .root_module = b.createModule(.{
                .target = b.resolveTargetQuery(t.query),
                .optimize = .ReleaseFast,
            }),
        });

        const flags: []const []const u8 = if (os == .linux)
            &.{ "-std=gnu11", "-D_GNU_SOURCE", "-fvisibility=hidden" }
        else
            &.{ "-std=gnu11", "-fvisibility=hidden" };
        lib.root_module.addCSourceFiles(.{ .root = b.path("dav1d"), .files = &sources, .flags = flags });
        if (os == .windows) {
            lib.root_module.addCSourceFiles(.{ .root = b.path("dav1d"), .files = &.{"src/win32/thread.c"}, .flags = flags });
        }
        for ([_][]const u8{ "8", "16" }) |depth| {
            const depth_flags = std.mem.concat(b.allocator, []const u8, &.{ flags, &.{b.fmt("-DBITDEPTH={s}", .{depth})} }) catch @panic("OOM");
            lib.root_module.addCSourceFiles(.{ .root = b.path("dav1d"), .files = &bitdepth_sources, .flags = depth_flags });
        }
        lib.root_module.addIncludePath(generated.getDirectory());
        lib.root_module.addIncludePath(b.path("dav1d"));
        lib.root_module.addIncludePath(b.path("dav1d/include"));
        lib.root_module.addIncludePath(b.path("dav1d/include/dav1d"));
        lib.root_module.link_libc = true;

        for (asm_sources) |name| {
            const run = b.addRunArtifact(nasm);
            run.addArgs(&.{ "-f", t.nasm_format });
            run.addPrefixedDirectoryArg("-I", b.path("dav1d/src/"));
            run.addPrefixedDirectoryArg("-I", generated.getDirectory());
            run.addFileArg(b.path(b.fmt("dav1d/src/x86/{s}.asm", .{name})));
            run.addArg("-o");
            const object = run.addOutputFileArg(b.fmt("{s}.o", .{name}));
            lib.root_module.addObjectFile(object);
        }

        const install = b.addInstallArtifact(lib, .{
            .dest_dir = .{ .override = .{ .custom = b.fmt("../.build/dav1d/{s}", .{t.out}) } },
        });
        b.getInstallStep().dependOn(&install.step);
    }
}
