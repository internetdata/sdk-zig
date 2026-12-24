//! Builds a client no batch could run on, which `init` must refuse in every optimize mode. A refusal is a panic, since
//! `Client.InitError` is public and a new member in it would break a caller's exhaustive `switch`, and a panic ends the
//! process, so this is a program of its own and not a test.

const std = @import("std");
const internetdata = @import("internetdata");

pub fn main(init: std.process.Init) !void {
    var client = try internetdata.Client.init(init.gpa, init.io, .{ .concurrency = 0 });
    client.deinit();
}
