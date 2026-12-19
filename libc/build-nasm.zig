const std = @import("std");

const sources = [_][]const u8{
    "asm/nasm.c",
    "stdlib/snprintf.c",     "stdlib/vsnprintf.c",  "stdlib/strlcpy.c",     "stdlib/strnlen.c",
    "nasmlib/ver.c",         "nasmlib/alloc.c",     "nasmlib/asprintf.c",   "nasmlib/crc32b.c",
    "nasmlib/crc64.c",       "nasmlib/md5c.c",      "nasmlib/string.c",     "nasmlib/nctype.c",
    "nasmlib/file.c",        "nasmlib/fileio.c",    "nasmlib/mmap.c",       "nasmlib/realpath.c",
    "nasmlib/path.c",        "nasmlib/ilog2.c",     "nasmlib/numstr.c",     "nasmlib/rlimit.c",
    "nasmlib/zerobuf.c",     "nasmlib/bsi.c",       "nasmlib/rbtree.c",     "nasmlib/hashtbl.c",
    "nasmlib/raa.c",         "nasmlib/saa.c",       "nasmlib/strlist.c",    "nasmlib/perfhash.c",
    "nasmlib/badenum.c",     "nasmlib/readnum.c",   "common/common.c",      "common/errstubs.c",
    "x86/insnsa.c",          "x86/insnsb.c",        "x86/insnsn.c",         "x86/regs.c",
    "x86/regvals.c",         "x86/regflags.c",      "x86/iflag.c",          "zlib/adler32.c",
    "zlib/crc32.c",          "zlib/infback.c",      "zlib/inffast.c",       "zlib/inflate.c",
    "zlib/inftrees.c",       "zlib/zutil.c",        "asm/error.c",          "asm/floats.c",
    "asm/directiv.c",        "asm/pragma.c",        "asm/assemble.c",       "asm/labels.c",
    "asm/parser.c",          "asm/preproc.c",       "asm/quote.c",          "asm/listing.c",
    "asm/eval.c",            "asm/exprlib.c",       "asm/exprdump.c",       "asm/stdscan.c",
    "asm/getbool.c",         "asm/strfunc.c",       "asm/segalloc.c",       "asm/rdstrnum.c",
    "asm/srcfile.c",         "asm/directbl.c",      "asm/pptok.c",          "asm/tokhash.c",
    "asm/uncompress.c",      "macros/macros.c",     "asm/warnings.c",       "output/outform.c",
    "output/outlib.c",       "output/nulldbg.c",    "output/nullout.c",     "output/outbin.c",
    "output/outaout.c",      "output/outcoff.c",    "output/outelf.c",      "output/outobj.c",
    "output/outas86.c",      "output/outdbg.c",     "output/outieee.c",     "output/outmacho.c",
    "output/codeview.c",
};

const include_dirs = [_][]const u8{ ".", "include", "x86", "asm", "disasm", "output", "zlib" };

pub fn addNasm(b: *std.Build) ?*std.Build.Step.Compile {
    const nasm = b.lazyDependency("nasm", .{}) orelse return null;
    const target = b.graph.host;
    const os = target.result.os.tag;
    const posix = os != .windows;

    const config = b.addConfigHeader(.{ .style = .{ .autoconf_undef = nasm.path("config/config.h.in") }, .include_path = "config/config.h" }, .{
        .PACKAGE_NAME = "nasm",
        .PACKAGE_TARNAME = "nasm",
        .PACKAGE_VERSION = "3.02",
        .PACKAGE_STRING = "nasm 3.02",
        .PACKAGE_BUGREPORT = "",
        .PACKAGE_URL = "",
        .STDC_HEADERS = 1,
        .WORDS_LITTLEENDIAN = 1,
        .HAVE_STDARG_H = 1,
        .HAVE_STDBOOL_H = 1,
        .HAVE_STDINT_H = 1,
        .HAVE_INTTYPES_H = 1,
        .HAVE_STDIO_H = 1,
        .HAVE_STDLIB_H = 1,
        .HAVE_STRING_H = 1,
        .HAVE_WCHAR_H = 1,
        .HAVE_STDNORETURN_H = 1,
        .HAVE_SYS_TYPES_H = 1,
        .HAVE_SYS_STAT_H = 1,
        .HAVE_FCNTL_H = 1,
        .HAVE_UINTPTR_T = 1,
        .HAVE_UINTMAX_T = 1,
        .HAVE_UNSIGNED_LONG_LONG_INT = 1,
        .HAVE__BOOL = 1,
        .HAVE_STDC_INLINE = 1,
        .HAVE_VARIADIC_MACROS = 1,
        .HAVE_TYPEOF = 1,
        .HAVE_FUNC_NAME = 1,
        .HAVE_SNPRINTF = 1,
        .HAVE_VSNPRINTF = 1,
        .HAVE_STRNLEN = 1,
        .HAVE_DECL_STRNLEN = 1,
        .HAVE_STRUCT_STAT = 1,
        .HAVE_STAT = 1,
        .HAVE_FSTAT = 1,
        .HAVE_S_ISREG = 1,
        .HAVE_ISASCII = 1,
        .HAVE_ISCNTRL = 1,
        .HAVE___BUILTIN_BSWAP16 = 1,
        .HAVE___BUILTIN_BSWAP32 = 1,
        .HAVE___BUILTIN_BSWAP64 = 1,
        .HAVE___BUILTIN_CHOOSE_EXPR = 1,
        .HAVE___BUILTIN_CLZ = 1,
        .HAVE___BUILTIN_CLZLL = 1,
        .HAVE___BUILTIN_CONSTANT_P = 1,
        .HAVE___BUILTIN_EXPECT = 1,
        .HAVE___BUILTIN_PREFETCH = 1,
        .HAVE___BUILTIN_UNREACHABLE = 1,
        .HAVE_FUNC_ATTRIBUTE_COLD = 1,
        .HAVE_FUNC_ATTRIBUTE_CONST = 1,
        .HAVE_FUNC_ATTRIBUTE_MALLOC = 1,
        .HAVE_FUNC_ATTRIBUTE_NORETURN = 1,
        .HAVE_FUNC_ATTRIBUTE_PURE = 1,
        .HAVE_FUNC_ATTRIBUTE_UNUSED = 1,
        .HAVE_FUNC_ATTRIBUTE_3_FORMAT = 1,
        .HAVE_FUNC_ATTRIBUTE_1_ALLOC_SIZE = 1,
        .HAVE_FUNC_ATTRIBUTE_2_ALLOC_SIZE = 1,
        .HAVE_FUNC_ATTRIBUTE_RETURNS_NONNULL = 1,
        .HAVE_FUNC_ATTRIBUTE_SENTINEL = 1,
        .HAVE_FILENO = 1,
        .HAVE_UNISTD_H = 1,
        .HAVE_STRINGS_H = 1,
        .HAVE_STRCASECMP = 1,
        .HAVE_STRNCASECMP = 1,
        .HAVE_DECL_STRCASECMP = 1,
        .HAVE_DECL_STRNCASECMP = 1,
        .HAVE_ACCESS = 1,
        .HAVE_FTRUNCATE = 1,
        .HAVE_REALPATH = if (posix) @as(?u8, 1) else null,
        .HAVE_FSEEKO = if (posix) @as(?u8, 1) else null,
        .HAVE_SYS_MMAN_H = if (posix) @as(?u8, 1) else null,
        .HAVE_MMAP = if (posix) @as(?u8, 1) else null,
        .HAVE_GETPAGESIZE = if (posix) @as(?u8, 1) else null,
        .HAVE_SYSCONF = if (posix) @as(?u8, 1) else null,
        .HAVE_PATHCONF = if (posix) @as(?u8, 1) else null,
        .HAVE_SYS_PARAM_H = if (posix) @as(?u8, 1) else null,
        .HAVE_SYS_RESOURCE_H = if (posix) @as(?u8, 1) else null,
        .HAVE_GETRLIMIT = if (posix) @as(?u8, 1) else null,
        .HAVE_STRSEP = if (posix) @as(?u8, 1) else null,
        .HAVE_DECL_STRSEP = if (posix) @as(?u8, 1) else null,
        .HAVE_GETUID = if (posix) @as(?u8, 1) else null,
        .HAVE_GETGID = if (posix) @as(?u8, 1) else null,
        .HAVE_ENDIAN_H = if (os == .linux) @as(?u8, 1) else null,
        .HAVE_BYTESWAP_H = if (os == .linux) @as(?u8, 1) else null,
        .HAVE_MACHINE_ENDIAN_H = if (os == .macos) @as(?u8, 1) else null,
        .HAVE_STRLCPY = if (os == .macos) @as(?u8, 1) else null,
        .HAVE_DECL_STRLCPY = if (os == .macos) @as(?u8, 1) else null,
        .HAVE_IO_H = if (!posix) @as(?u8, 1) else null,
        .HAVE_STRICMP = if (!posix) @as(?u8, 1) else null,
        .HAVE_STRNICMP = if (!posix) @as(?u8, 1) else null,
        .HAVE_DECL_STRICMP = if (!posix) @as(?u8, 1) else null,
        .HAVE_DECL_STRNICMP = if (!posix) @as(?u8, 1) else null,
        .HAVE__FULLPATH = if (!posix) @as(?u8, 1) else null,
        .HAVE__ACCESS = if (!posix) @as(?u8, 1) else null,
        .HAVE__CHSIZE = if (!posix) @as(?u8, 1) else null,
        .HAVE__CHSIZE_S = if (!posix) @as(?u8, 1) else null,
        .HAVE__FILENO = if (!posix) @as(?u8, 1) else null,
        .HAVE__FSEEKI64 = if (!posix) @as(?u8, 1) else null,
        .HAVE__STATI64 = if (!posix) @as(?u8, 1) else null,
        .HAVE__FSTATI64 = if (!posix) @as(?u8, 1) else null,
        .HAVE_STRUCT__STATI64 = if (!posix) @as(?u8, 1) else null,
        .HAVE_INTRIN_H = if (!posix) @as(?u8, 1) else null,
        .HAVE_MEMPCPY = if (!posix) @as(?u8, 1) else null,
    });

    leaveRestUndefined(b, config, nasm.path("config/config.h.in"));

    const exe = b.addExecutable(.{
        .name = "nasm",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = .ReleaseFast,
        }),
    });
    exe.root_module.addConfigHeader(config);
    exe.root_module.addCSourceFiles(.{
        .root = nasm.path(""),
        .files = &sources,
        .flags = &.{ "-std=gnu11", "-DHAVE_CONFIG_H", "-fwrapv", "-fno-strict-aliasing", "-Wno-date-time" },
    });
    for (include_dirs) |dir| exe.root_module.addIncludePath(nasm.path(dir));
    exe.root_module.link_libc = true;
    return exe;
}

pub fn build(b: *std.Build) void {
    const exe = addNasm(b) orelse return;
    const install = b.addInstallArtifact(exe, .{
        .dest_dir = .{ .override = .{ .custom = "../.build/nasm" } },
    });
    b.getInstallStep().dependOn(&install.step);
}

fn leaveRestUndefined(b: *std.Build, config: *std.Build.Step.ConfigHeader, template: std.Build.LazyPath) void {
    const text = std.fs.cwd().readFileAlloc(b.allocator, template.getPath(b), 1 << 20) catch @panic("cannot read NASM config.h.in");
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        const directive = std.mem.trimLeft(u8, line, " \t");
        if (!std.mem.startsWith(u8, directive, "#")) continue;
        const rest = std.mem.trimLeft(u8, directive[1..], " \t");
        if (!std.mem.startsWith(u8, rest, "undef ")) continue;
        const name = std.mem.trim(u8, rest["undef ".len..], " \t");
        if (config.values.contains(name)) continue;
        config.addValue(name, ?u8, null);
    }
}
