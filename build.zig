const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // The manifest is the one place the version lives; the library reads it
    // back through this so its user agent cannot drift from what was released.
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", @import("build.zig.zon").version);
    const options_module = build_options.createModule();

    const internetdata = b.addModule("internetdata", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "build_options", .module = options_module }},
    });

    const test_step = b.step("test", "Run the unit and conformance tests");
    const unit_tests = b.addTest(.{ .root_module = internetdata });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
    const suites = [_][]const u8{
        "test/conformance.zig",
        "test/client.zig",
        "test/sharing.zig",
        "test/agent.zig",
        "test/oauth.zig",
        "test/timeout.zig",
        "test/readme.zig",
    };
    for (suites) |path| {
        test_step.dependOn(&b.addRunArtifact(suite(b, internetdata, target, optimize, path)).step);
    }

    // `init` refuses what no batch can run on with a panic, which has to hold in ReleaseFast, where an assert is
    // compiled out. So this program and the library it imports are built that way whatever `-Doptimize` says.
    const fast = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{.{ .name = "build_options", .module = options_module }},
    });
    const refused = b.addExecutable(.{ .name = "refused", .root_module = b.createModule(.{
        .root_source_file = b.path("test/refused.zig"),
        .target = target,
        .optimize = .ReleaseFast,
        .imports = &.{.{ .name = "internetdata", .module = fast }},
    }) });
    const run_refused = b.addRunArtifact(refused);
    run_refused.expectStdErrMatch("concurrency must be at least 1");
    test_step.dependOn(&run_refused.step);

    // Built by CI so the programs the README points at cannot go stale.
    const example_step = b.step("example", "Build the example programs into zig-out/bin");
    for ([_][]const u8{ "lookup", "catalog" }) |name| {
        const example = b.addExecutable(.{
            .name = name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("example/{s}.zig", .{name})),
                .target = target,
                .optimize = optimize,
                .imports = &.{.{ .name = "internetdata", .module = internetdata }},
            }),
        });
        example_step.dependOn(&b.addInstallArtifact(example, .{}).step);
    }

    // Kept out of `test` so a plain build stays offline and needs no credential.
    const live_step = b.step("live", "Query the real API (needs network and an API key)");
    const live_tests = suite(b, internetdata, target, optimize, "test/live.zig");
    const run_live = b.addRunArtifact(live_tests);
    run_live.has_side_effects = true;
    live_step.dependOn(&run_live.step);
}

/// A test binary that consumes the library the way a dependent package does,
/// through its published module name, with the shared conformance corpus
/// embedded so a missing or malformed one is a build failure.
fn suite(
    b: *std.Build,
    internetdata: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    path: []const u8,
) *std.Build.Step.Compile {
    const tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path(path),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "internetdata", .module = internetdata }},
    }) });
    tests.root_module.addAnonymousImport("corpus", .{
        .root_source_file = b.path("testdata/testdata.json"),
    });
    return tests;
}
