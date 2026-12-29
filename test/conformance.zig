//! Asserts the shared conformance corpus that every InternetData SDK asserts.
//!
//! The corpus is generated into testdata/ and is identical across languages, so
//! a behavior that drifts here fails here rather than surfacing as two client
//! libraries quietly disagreeing about the same address or the same refusal.

const std = @import("std");
const internetdata = @import("internetdata");

const support = @import("support.zig");
const corpus = support.corpus;

const Harness = support.Harness;
const Route = support.Route;

const metadata_path = "/api/v2/database/metadata";
const download_path = "/api/v2/database/download";

test "isBogon matches the canonical ranges" {
    const data = try corpus.load(std.testing.allocator);
    defer data.deinit();

    for (data.value.isBogon) |case| {
        std.testing.expectEqual(case.expect, internetdata.isBogon(case.ip)) catch |err| {
            std.debug.print("isBogon({s}) should be {} ({s})\n", .{ case.ip, case.expect, case.why });
            return err;
        };
    }
}

// A server listening on :: sees every IPv4 visitor as ::ffff:a.b.c.d. Read whole
// that is inside ::ffff:0:0/96, so an SDK that did not unmap answered each one
// locally as a bogon.
test "an IPv4-mapped address is the IPv4 address it carries" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    for (data.value.ipv4Mapped) |case| {
        errdefer std.debug.print("{s} carries {s} ({s})\n", .{ case.ip, case.carries, case.why });
        try std.testing.expectEqual(case.expect, internetdata.isBogon(case.ip));

        const harness = try Harness.start(gpa);
        defer harness.deinit();
        try harness.stub.routeLookup(case.carries);
        var client = try harness.client(.{ .retries = 0 });
        defer client.deinit();

        const result = try client.lookup(case.ip);
        defer result.deinit();
        try std.testing.expectEqualStrings(case.carries, result.value.ip);
        try std.testing.expectEqual(case.expect, result.value.is_bogon);
        if (case.expect) {
            try std.testing.expectEqual(0, harness.stub.callCount());
        } else {
            try std.testing.expect(harness.stub.calledOnly(try harness.stub.printed("/{s}", .{case.carries})));
            const again = try client.lookup(case.carries);
            defer again.deinit();
            try std.testing.expectEqual(1, harness.stub.callCount());
        }

        // The mapped form alone: asked beside its plain form, a batch that sent
        // the address as given would still have been answered for the plain one.
        var fresh = try harness.client(.{ .retries = 0 });
        defer fresh.deinit();
        const before = harness.stub.callCount();
        var batch = try fresh.lookupBatch(&.{case.ip}, .{});
        defer batch.deinit();
        try std.testing.expectEqual(1, batch.count());
        try std.testing.expectEqualStrings(case.ip, batch.keys()[0]);
        try std.testing.expectEqualStrings(case.carries, batch.get(case.ip).?.ok.value.ip);
        if (case.expect) {
            try std.testing.expectEqual(before, harness.stub.callCount());
        } else {
            try std.testing.expectEqual(before + 1, harness.stub.callCount());
            const sent = try std.json.parseFromSlice(struct { ips: []const []const u8 }, gpa, harness.stub.seen()[before].body, .{});
            defer sent.deinit();
            try std.testing.expectEqual(1, sent.value.ips.len);
            try std.testing.expectEqualStrings(case.carries, sent.value.ips[0]);
        }
    }
}

const SentBatch = struct {
    ips: []const []const u8,
    user_agents: ?std.json.ArrayHashMap([]const u8) = null,
};

/// An origin answering every spelling of a group (and the text it carries) with
/// the answer for the carried text, so what counts is how many requests arrive
/// and for which text, never whether one was answered.
fn routeSpellings(harness: *Harness, case: corpus.SpellingCase) !void {
    const body = try support.lookupBody(harness.stub.arena.allocator(), case.carries, "");
    try harness.stub.route(try harness.stub.printed("/{s}", .{case.carries}), .ok(body));
    for (case.ips) |ip| {
        try harness.stub.route(try harness.stub.printed("/{s}", .{ip}), .ok(body));
    }
}

// One IPv6 address has many spellings, and the API answers each in one text, so
// the cache, the board of requests in the air and the request itself read it.
test "every spelling of an IPv6 address is one request, for its canonical text" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    // Every group is measured before failing, so one run names each it got wrong.
    var wrong: ?anyerror = null;
    for (data.value.ipv6Spellings) |case| {
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        try routeSpellings(harness, case);
        var client = try harness.client(.{ .retries = 0 });
        defer client.deinit();

        for (case.ips) |ip| {
            const result = try client.lookup(ip);
            defer result.deinit();
            try std.testing.expectEqualStrings(case.carries, result.value.ip);
        }
        if (!harness.stub.calledOnly(try harness.stub.printed("/{s}", .{case.carries}))) {
            std.debug.print("{s} ({s}): {d} requests\n", .{ case.carries, case.why, harness.stub.callCount() });
            wrong = error.TestExpectedEqual;
        }
    }
    if (wrong) |err| return err;
}

test "a batch of spellings sends the address once and keys each answer as passed" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    // Every group is measured before failing, so one run names each it got wrong.
    var wrong: ?anyerror = null;
    // The cache off as well: a batch holds an address once whatever remembers it.
    for ([_]bool{ true, false }) |cached| {
        for (data.value.ipv6Spellings) |case| {
            const harness = try Harness.start(gpa);
            defer harness.deinit();
            try routeSpellings(harness, case);
            var client = try harness.client(.{ .retries = 0, .cache = if (cached) .{} else null });
            defer client.deinit();

            var batch = try client.lookupBatch(case.ips, .{});
            defer batch.deinit();
            try std.testing.expectEqual(1, harness.stub.callCount());
            const sent = try std.json.parseFromSlice(SentBatch, gpa, harness.stub.seen()[0].body, .{});
            defer sent.deinit();
            if (sent.value.ips.len != 1 or !std.mem.eql(u8, case.carries, sent.value.ips[0])) {
                std.debug.print("{s} ({s}): the batch body held {d} addresses, the first {s}\n", .{
                    case.carries,
                    case.why,
                    sent.value.ips.len,
                    sent.value.ips[0],
                });
                wrong = error.TestExpectedEqual;
                continue;
            }

            try std.testing.expectEqual(case.ips.len, batch.count());
            for (case.ips, batch.keys()) |ip, key| {
                try std.testing.expectEqualStrings(ip, key);
                try std.testing.expectEqualStrings(case.carries, batch.get(ip).?.ok.value.ip);
            }
            if (cached) {
                // Landed under the canonical text, so any spelling is then a hit.
                const hit = try client.lookup(case.ips[case.ips.len - 1]);
                defer hit.deinit();
                try std.testing.expectEqual(1, harness.stub.callCount());
            }
        }
    }
    if (wrong) |err| return err;
}

test "a batch sends one agent under the canonical text of an address's spellings" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    // Every group is measured before failing, so one run names each it got wrong.
    var wrong: ?anyerror = null;
    for (data.value.ipv6Spellings) |case| {
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        try routeSpellings(harness, case);
        var client = try harness.client(.{ .retries = 0 });
        defer client.deinit();

        var agents: std.StringHashMapUnmanaged([]const u8) = .empty;
        defer agents.deinit(gpa);
        for (case.ips) |ip| {
            try agents.put(gpa, ip, "agent-a");
        }
        var batch = try client.lookupBatch(case.ips, .{ .user_agents = agents });
        defer batch.deinit();

        const sent = try std.json.parseFromSlice(SentBatch, gpa, harness.stub.seen()[0].body, .{});
        defer sent.deinit();
        const carried_agent = if (sent.value.user_agents) |held| held.map.get(case.carries) else null;
        if (harness.stub.callCount() != 1 or sent.value.ips.len != 1 or
            !std.mem.eql(u8, case.carries, sent.value.ips[0]) or
            carried_agent == null or !std.mem.eql(u8, "agent-a", carried_agent.?))
        {
            std.debug.print("{s} ({s}): {d} requests, the batch body held {d} addresses, the agent under {s}: {?s}\n", .{
                case.carries,
                case.why,
                harness.stub.callCount(),
                sent.value.ips.len,
                case.carries,
                carried_agent,
            });
            wrong = error.TestExpectedEqual;
        }
        for (case.ips) |ip| {
            try std.testing.expect(batch.get(ip).? == .ok);
        }
    }
    if (wrong) |err| return err;
}

// RFC 5952: lowercase hex, no leading zeros, the first longest run of two or more
// zero groups as `::`, and no `::` for one zero group. A zoned address is sent as
// given.
test "the text sent is RFC 5952's, and a zoned address is sent as given" {
    const gpa = std.testing.allocator;
    const cases = [_][2][]const u8{
        .{ "2606:4700:0:0:1:0:0:1111", "2606:4700::1:0:0:1111" },
        .{ "2606:4700:0:1:0:0:0:1111", "2606:4700:0:1::1111" },
        .{ "2606:4700:4700:1:0:0:0:0", "2606:4700:4700:1::" },
        .{ "2606:4700:0:4700:1:2:3:4", "2606:4700:0:4700:1:2:3:4" },
        .{ "2A00:1450:4001:0801:0000:0000:0000:200E", "2a00:1450:4001:801::200e" },
        .{ "0:0:0:0:0:ffff:808:808", "8.8.8.8" },
        .{ "::FFFF:8.8.8.8", "8.8.8.8" },
        .{ "8.8.8.8", "8.8.8.8" },
        .{ "2606:4700:4700::1111%eth0", "2606:4700:4700::1111%eth0" },
    };
    for (cases) |case| {
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        try harness.stub.routeLookup(case[0]);
        try harness.stub.routeLookup(case[1]);
        var client = try harness.client(.{ .retries = 0 });
        defer client.deinit();

        errdefer std.debug.print("{s} should be sent as {s}\n", .{ case[0], case[1] });
        const result = try client.lookup(case[0]);
        defer result.deinit();
        try std.testing.expect(harness.stub.calledOnly(try harness.stub.printed("/{s}", .{case[1]})));
    }
}

test "a bogon is answered locally, with the ip it was passed as" {
    const gpa = std.testing.allocator;
    const harness = try Harness.start(gpa);
    defer harness.deinit();
    var client = try harness.client(.{ .retries = 0 });
    defer client.deinit();

    const spelling = "FE80:0:0:0:0:0:0:1";
    const result = try client.lookup(spelling);
    defer result.deinit();
    try std.testing.expect(result.value.is_bogon);
    try std.testing.expectEqualStrings(spelling, result.value.ip);

    var batch = try client.lookupBatch(&.{ spelling, "fe80::1" }, .{});
    defer batch.deinit();
    try std.testing.expectEqual(2, batch.count());
    try std.testing.expectEqualStrings(spelling, batch.get(spelling).?.ok.value.ip);
    try std.testing.expectEqualStrings("fe80::1", batch.get("fe80::1").?.ok.value.ip);
    try std.testing.expectEqual(0, harness.stub.callCount());
}

// The API answers an AS, a domain and the caller's own address at the lookup's
// path, so such text is refused unsent. The whole message is asserted, so none
// of the text, which a visitor may have written, is in it.
test "text that is no address is refused with nothing sent, in a message holding none of it" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();
    const section = data.value.notAddresses;
    const message = "not an IP address: look up an AS with lookupAsn, and a domain with lookupDomain";
    try std.testing.expect(std.mem.startsWith(u8, message, section.expect.messageStarts));

    const harness = try Harness.start(gpa);
    defer harness.deinit();
    var client = try harness.client(.{});
    defer client.deinit();
    for (section.texts) |text| {
        errdefer std.debug.print("notAddresses \"{s}\"\n", .{text});
        var diagnostics: internetdata.Diagnostics = .{};
        defer diagnostics.deinit();
        if (client.lookupWith(text, .{ .diagnostics = &diagnostics })) |answer| {
            answer.deinit();
            return error.TestExpectedError;
        } else |err| {
            try std.testing.expectEqualStrings(section.expect.kind, internetdata.kindName(err));
            try std.testing.expectEqual(section.expect.retryable, internetdata.isRetryable(err));
        }
        try std.testing.expectEqualStrings(message, diagnostics.message());
        try std.testing.expectEqual(section.expect.requests, harness.stub.callCount());
    }
}

// Each value through a real 429, with one retry. None may hold the call for the
// time it names.
test "a 429 is retried, whatever Retry-After it carries" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();
    const section = data.value.retryAfter;

    // Every value is measured before failing, so one run names each it got wrong.
    var wrong: ?anyerror = null;
    for (section.cases) |case| {
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        const arena = harness.stub.arena.allocator();
        try harness.stub.route("/8.8.8.8", .{
            .status = section.status,
            .body = try corpus.json(arena, section.body),
            .headers = try arena.dupe(Route.Header, &.{.{ .name = "Retry-After", .value = case.value }}),
        });
        var client = try harness.client(.{ .retries = 1 });
        defer client.deinit();
        var diagnostics: internetdata.Diagnostics = .{};
        defer diagnostics.deinit();

        const started = std.Io.Clock.awake.now(harness.io());
        const got: ?internetdata.CallError = if (client.lookupWith("8.8.8.8", .{ .diagnostics = &diagnostics })) |answer| blk: {
            answer.deinit();
            break :blk null;
        } else |err| err;
        const elapsed_ms = started.untilNow(harness.io(), .awake).toMilliseconds();

        // What the header was read as: a wait of nothing, one too long to sleep,
        // or nothing readable. The last is a named exception to `quota`: this
        // library reads any Retry-After as a rate limit, on purpose, since a
        // value it cannot read still says the server asked it to wait.
        const seconds = diagnostics.retry_after_s;
        const read = if (std.mem.eql(u8, case.expect, "wait"))
            seconds != null and seconds.? == 0
        else if (std.mem.eql(u8, case.expect, "backoff"))
            seconds != null and seconds.? > 2_147_483
        else
            std.mem.eql(u8, case.expect, "quota") and seconds == null;
        if (got == null or got.? != error.RateLimited or harness.stub.callCount() != 2 or !read or elapsed_ms > 5000) {
            std.debug.print("retryAfter/{s} ({s}): {?}, {d} requests, {?d} s, {d} ms\n", .{
                case.value, case.expect, got, harness.stub.callCount(), seconds, elapsed_ms,
            });
            wrong = error.TestExpectedEqual;
        }
    }
    if (wrong) |err| return err;
}

test "a 200 that is no answer is a retried server error" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();
    const section = data.value.unreadable;

    // Every body is measured before failing, so one run names each it got wrong.
    var wrong: ?anyerror = null;
    for ([_][]const corpus.Unreadable.Text{ section.controls, section.cases }, 0..) |group, index| {
        const refused = index == 1;
        for (group) |case| {
            const harness = try Harness.start(gpa);
            defer harness.deinit();
            try harness.stub.route("/146.70.116.130", .{ .status = section.status, .body = case.text });
            var client = try harness.client(.{ .retries = 1 });
            defer client.deinit();
            var diagnostics: internetdata.Diagnostics = .{};
            defer diagnostics.deinit();

            if (client.lookupWith("146.70.116.130", .{ .diagnostics = &diagnostics })) |answer| {
                answer.deinit();
                if (refused) {
                    std.debug.print("unreadable/{s}: answered, want {s}\n", .{ case.name, section.expect.kind });
                    wrong = error.TestExpectedError;
                }
            } else |err| {
                if (!refused or !std.mem.eql(u8, section.expect.kind, internetdata.kindName(err)) or
                    internetdata.isRetryable(err) != section.expect.retryable or
                    diagnostics.status != section.status or harness.stub.callCount() != 2)
                {
                    std.debug.print("unreadable/{s}: {t}, {d} requests, status {?d}\n", .{
                        case.name, err, harness.stub.callCount(), diagnostics.status,
                    });
                    wrong = error.TestExpectedEqual;
                }
            }
        }
    }
    if (wrong) |err| return err;
}

test "a bogon is answered locally in the widest shape" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();
    const want = data.value.bogonResponse;

    const harness = try Harness.start(gpa);
    defer harness.deinit();
    var client = try harness.client(.{});
    defer client.deinit();

    const result = try client.lookup("10.0.0.1");
    defer result.deinit();

    try std.testing.expect(result.value.is_bogon);
    try std.testing.expectEqualStrings("10.0.0.1", result.value.ip);
    try std.testing.expectEqualStrings("", result.raw);
    for (want.flagsFalse) |name| {
        try std.testing.expectEqual(corpus.Member{ .flag = false }, corpus.member(result.value, name));
    }
    for (want.emptyObjects) |name| {
        try std.testing.expectEqual(corpus.Member.empty_object, corpus.member(result.value, name));
    }
    for (want.emptyLists) |name| {
        try std.testing.expectEqual(corpus.Member.empty_list, corpus.member(result.value, name));
    }
    // Member for member, the corpus's answer with the address filled in.
    const encoded = try std.json.Stringify.valueAlloc(gpa, result.value, .{ .emit_null_optional_fields = false });
    defer gpa.free(encoded);
    const answered = try std.json.parseFromSlice(std.json.Value, gpa, encoded, .{});
    defer answered.deinit();
    try std.testing.expectEqual(want.answer.object.count() + 1, answered.value.object.count());
    try std.testing.expectEqualStrings("10.0.0.1", answered.value.object.get("ip").?.string);
    var members = want.answer.object.iterator();
    while (members.next()) |entry| {
        const got = answered.value.object.get(entry.key_ptr.*) orelse {
            std.debug.print("a bogon carries no {s}\n", .{entry.key_ptr.*});
            return error.TestExpectedEqual;
        };
        if (!corpus.sameJson(entry.value_ptr.*, got)) {
            std.debug.print("a bogon's {s} is {f}, expected {f}\n", .{
                entry.key_ptr.*,
                std.json.fmt(got, .{}),
                std.json.fmt(entry.value_ptr.*, .{}),
            });
            return error.TestExpectedEqual;
        }
    }
    try std.testing.expectEqual(0, harness.stub.callCount());
    // The widest shape carries the reverse lookup empty, as its deprecated twin.
    try std.testing.expectEqual(0, result.value.reverse_ip.?.total);
    try std.testing.expectEqual(0, result.value.reverse_ip.?.domains.?.len);
}

// Every case is a plan's served answer: what the plan leaves out must come back
// null, never false, "" or 0, and that includes the paid members inside an object
// every plan answers and the eight flags, `asn.type`, `company` and `abuse`. A
// capped answer raises `quota_exceeded` instead, and its shape is read off the
// answer the error carries.
test "every plan shape keeps absent apart from false, in all three lookups" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    var raised: usize = 0;
    for (data.value.lookup) |case| {
        errdefer std.debug.print("{s}\n", .{case.name});
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        const path = if (std.mem.eql(u8, case.call, "lookupAsn"))
            try harness.stub.printed("/asn/{d}", .{case.target.integer})
        else if (std.mem.eql(u8, case.call, "lookupDomain"))
            try harness.stub.printed("/domain/{s}", .{case.target.string})
        else
            try harness.stub.printed("/{s}", .{case.target.string});
        try harness.stub.route(path, .{
            .status = case.status,
            .body = try corpus.json(harness.stub.arena.allocator(), case.body),
        });

        // Default retries: a capped answer must not be asked again, and the
        // request count below is what shows none was.
        var client = try harness.client(.{});
        defer client.deinit();
        for (0..case.repeat orelse 1) |_| {
            var diagnostics: internetdata.Diagnostics = .{};
            defer diagnostics.deinit();
            const options: internetdata.CallOptions = .{ .diagnostics = &diagnostics };
            if (std.mem.eql(u8, case.call, "lookupAsn")) {
                try expectOutcome(gpa, case, client.lookupAsnWith(@intCast(case.target.integer), options), &diagnostics, .asn);
            } else if (std.mem.eql(u8, case.call, "lookupDomain")) {
                try expectOutcome(gpa, case, client.lookupDomainWith(case.target.string, options), &diagnostics, .domain);
            } else {
                try expectOutcome(gpa, case, client.lookupWith(case.target.string, options), &diagnostics, .address);
            }
            if (case.expect.raises != null) raised += 1;
        }
        if (case.expect.httpRequests) |count| {
            try std.testing.expectEqual(count, harness.stub.callCount());
        } else {
            try std.testing.expect(harness.stub.calledOnly(path));
        }
    }
    // A corpus whose capped cases vanished would pass this test vacuously.
    try std.testing.expect(raised >= 5);
}

const Call = std.meta.Tag(internetdata.Diagnostics.Result);

/// A case that `raises` must fail with exactly that, carrying the answer its
/// `result` describes; any other must answer as its shape says.
fn expectOutcome(
    gpa: std.mem.Allocator,
    case: corpus.LookupCase,
    outcome: anytype,
    diagnostics: *internetdata.Diagnostics,
    call: Call,
) !void {
    const want = case.expect.raises orelse {
        const result = outcome catch |err| {
            std.debug.print("{s}: raised {s}\n", .{ case.name, internetdata.kindName(err) });
            return err;
        };
        defer result.deinit();
        return expectShape(gpa, result.value, shapeOf(case.expect), case.body, case.name);
    };
    if (outcome) |result| {
        result.deinit();
        std.debug.print("{s}: must raise {s}\n", .{ case.name, want.kind });
        return error.TestExpectedError;
    } else |err| {
        try expectRaised(want, err, diagnostics.*, case.name);
    }
    const held = diagnostics.result orelse {
        std.debug.print("{s}: the error carries no answer\n", .{case.name});
        return error.TestExpectedEqual;
    };
    try std.testing.expectEqual(call, std.meta.activeTag(held));
    const shape = case.expect.result orelse {
        std.debug.print("{s}: the corpus gives a raise no result\n", .{case.name});
        return error.TestExpectedEqual;
    };
    switch (held) {
        inline else => |answer| try expectShape(gpa, answer.value, shape, case.body, case.name),
    }
}

fn shapeOf(expect: corpus.LookupExpect) corpus.Shape {
    return .{
        .present = expect.present,
        .objects = expect.objects,
        .empty = expect.empty,
        .absent = expect.absent,
        .absentIn = expect.absentIn,
        .presentIn = expect.presentIn,
    };
}

/// What `raises` says of the error and the diagnostics behind it.
fn expectRaised(want: corpus.Raises, err: internetdata.CallError, diagnostics: internetdata.Diagnostics, name: []const u8) !void {
    errdefer std.debug.print("{s}: raised {s}, status {?d}, \"{s}\"\n", .{ name, internetdata.kindName(err), diagnostics.status, diagnostics.message() });
    try std.testing.expectEqualStrings(want.kind, internetdata.kindName(err));
    try std.testing.expectEqual(want.retryable, internetdata.isRetryable(err));
    try std.testing.expectEqual(want.status, diagnostics.status.?);
    try std.testing.expectEqualStrings(want.message, diagnostics.message());
}

fn expectShape(gpa: std.mem.Allocator, value: anytype, shape: corpus.Shape, body: std.json.Value, name: []const u8) !void {
    for (shape.present.map.keys(), shape.present.map.values()) |member, want| {
        corpus.expectPresent(value, member, want) catch |err| {
            std.debug.print("{s}: {s} must be present and {f}\n", .{ name, member, std.json.fmt(want, .{}) });
            return err;
        };
    }
    for (shape.objects) |member| {
        switch (corpus.member(value, member)) {
            .empty_object, .populated_object, .empty_list, .populated_list => {},
            else => {
                std.debug.print("{s}: {s} must be present as an object\n", .{ name, member });
                return error.TestExpectedEqual;
            },
        }
    }
    for (shape.empty) |member| {
        switch (corpus.member(value, member)) {
            .empty_object, .empty_list => {},
            else => {
                std.debug.print("{s}: {s} must be present and EMPTY\n", .{ name, member });
                return error.TestExpectedEqual;
            },
        }
    }
    // Absent is null, with no member held back: not false, not "", not an empty object.
    for (shape.absent) |member| {
        std.testing.expectEqual(corpus.Member.absent, corpus.member(value, member)) catch |err| {
            std.debug.print("{s}: {s} must be ABSENT\n", .{ name, member });
            return err;
        };
    }
    for (shape.absentIn.map.keys(), shape.absentIn.map.values()) |object, members| {
        try corpus.expectAbsentIn(value, object, members);
    }
    // Each member of an object with the value the body served for it, so a
    // decoder that read one member into another fails by name.
    for (shape.presentIn.map.keys(), shape.presentIn.map.values()) |object, members| {
        try corpus.expectPresentIn(value, object, members);
    }
    // Encoded again, the answer is the body it was served, so no member the
    // body holds was dropped, renamed or read as another type, at any depth, and
    // none the body left out was made up.
    const encoded = try std.json.Stringify.valueAlloc(gpa, value, .{ .emit_null_optional_fields = false });
    defer gpa.free(encoded);
    var decoded = try std.json.parseFromSlice(std.json.Value, gpa, encoded, .{});
    defer decoded.deinit();
    if (!corpus.sameJson(body, decoded.value)) {
        std.debug.print("{s}: decoded as {s}\n", .{ name, encoded });
        return error.TestExpectedEqual;
    }
}

// A lookup's refusal carries its message in `error` and a database's in `rc`,
// and every case is run against both kinds of call: the three lookups here, a
// database call and the download redirect below.
test "a lookup classifies every refusal by range and by Retry-After, never by an enumerated list" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    const paths = [_][]const u8{ "/146.70.116.130", "/asn/9009", "/domain/example.com" };
    for (data.value.errors) |case| for (paths) |path| {
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        try routeFailure(harness, path, case);

        // A case that must not be retried gets retries anyway, and the request
        // count is what shows none was spent; a retryable one gets none, so it
        // surfaces rather than looping.
        var client = try harness.client(.{ .retries = if (case.expect.retryable) 0 else 2 });
        defer client.deinit();

        var diagnostics: internetdata.Diagnostics = .{};
        const options: internetdata.CallOptions = .{ .diagnostics = &diagnostics };
        const err = if (path[1] == 'a')
            failureOf(client.lookupAsnWith(9009, options), case.name)
        else if (path[1] == 'd')
            failureOf(client.lookupDomainWith("example.com", options), case.name)
        else
            failureOf(client.lookupWith("146.70.116.130", options), case.name);
        std.testing.expectEqual(1, harness.stub.callCount()) catch |e| {
            std.debug.print("{s} on {s}: retried\n", .{ case.name, path });
            return e;
        };
        try expectCase(case, err, diagnostics);
    };
}

test "a batch dedupes, short circuits bogons and keys by address" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();
    const case = data.value.batchCase("dedup-bogon-and-order-free-keying");

    const harness = try Harness.start(gpa);
    defer harness.deinit();
    try harness.stub.routeLookup("1.1.1.1");
    try harness.stub.routeLookup("8.8.8.8");

    var client = try harness.client(.{});
    defer client.deinit();
    var batch = try client.lookupBatch(case.input, .{});
    defer batch.deinit();

    // Keyed by address, not positional, and in the order each was first seen.
    try std.testing.expectEqual(case.expect.keys.len, batch.count());
    for (case.expect.keys, batch.keys()) |want, got| {
        try std.testing.expectEqualStrings(want, got);
    }
    try std.testing.expectEqual(case.expect.httpRequests.?, harness.stub.callCount());
    for (case.expect.bogonKeys) |ip| {
        try std.testing.expect(batch.get(ip).?.ok.value.is_bogon);
    }
}

test "one bad address does not lose the rest of the batch" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();
    const case = data.value.batchCase("partial-failure-does-not-fail-the-batch");

    const harness = try Harness.start(gpa);
    defer harness.deinit();
    try harness.stub.routeLookup("1.1.1.1");

    var client = try harness.client(.{ .retries = 0 });
    defer client.deinit();
    var batch = try client.lookupBatch(case.input, .{});
    defer batch.deinit();

    for (case.expect.keys, batch.keys()) |want, got| {
        try std.testing.expectEqualStrings(want, got);
    }
    for (case.expect.errorKeys) |ip| {
        const failure = batch.get(ip).?.failed;
        const want = case.expect.errorKinds.?.object.get(ip).?.string;
        try std.testing.expectEqualStrings(want, internetdata.kindName(failure.err));
        try std.testing.expectEqualStrings(support.not_a_target, failure.diagnostics.message());
    }
    try std.testing.expectEqualStrings("1.1.1.1", batch.get("1.1.1.1").?.ok.value.ip);
}

test "a cache hit issues no second request" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();
    const case = data.value.batchCase("cache-hit-issues-no-second-request");

    const harness = try Harness.start(gpa);
    defer harness.deinit();
    try harness.stub.routeLookup("1.1.1.1");

    var client = try harness.client(.{});
    defer client.deinit();
    for (0..case.repeat orelse 1) |_| {
        var batch = try client.lookupBatch(case.input, .{});
        batch.deinit();
    }
    try std.testing.expectEqual(case.expect.httpRequests.?, harness.stub.callCount());
}

// Both the boundary and the absence of any cap: a batch of any size is chunks of
// 1000, never a refusal.
test "a large batch is sent in chunks of a thousand" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    for ([_][]const u8{ "chunks-of-one-thousand", "uncapped-input-is-chunked" }) |name| {
        const case = data.value.batchCase(name);
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        for (case.input) |ip| {
            try harness.stub.routeLookup(ip);
        }

        var client = try harness.client(.{ .cache = null });
        defer client.deinit();
        var batch = try client.lookupBatch(case.input, .{});
        defer batch.deinit();

        try std.testing.expectEqual(case.expect.keyCount.?, batch.count());
        std.testing.expectEqual(case.expect.httpRequests.?, harness.stub.callCount()) catch |err| {
            std.debug.print("{s}: requests\n", .{name});
            return err;
        };
        for (case.input) |ip| {
            try std.testing.expectEqualStrings(ip, batch.get(ip).?.ok.value.ip);
        }
    }
}

// A per-entry failure carries no headers, so its 429 can only be a spent
// allowance, and a 500 is the server's; neither is retried per entry, because
// retries belong to the call and the call succeeded.
test "an entry error is classified by its status" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();
    const case = data.value.batchCase("an-entry-error-is-classified-by-its-status");

    const harness = try Harness.start(gpa);
    defer harness.deinit();
    try harness.stub.routeLookup("1.1.1.1");
    try harness.stub.route("/8.8.8.8", .{
        .status = 429,
        .body = "{\"error\":\"overage cap reached; raise or remove it in Billing\"}",
    });
    try harness.stub.route("/9.9.9.9", .{ .status = 500, .body = "{\"error\":\"lookup failed\"}" });

    var client = try harness.client(.{ .retries = 3 });
    defer client.deinit();
    var batch = try client.lookupBatch(case.input, .{});
    defer batch.deinit();

    for (case.expect.keys, batch.keys()) |want, got| {
        try std.testing.expectEqualStrings(want, got);
    }
    var kinds = case.expect.errorKinds.?.object.iterator();
    while (kinds.next()) |entry| {
        const failure = batch.get(entry.key_ptr.*).?.failed;
        try std.testing.expectEqualStrings(entry.value_ptr.string, internetdata.kindName(failure.err));
    }
    try std.testing.expectEqual(case.expect.httpRequests.?, harness.stub.callCount());
}

// A capped entry is that entry's `quota_exceeded`, carrying its answer, and the
// batch still returns with every other entry answered; a second batch within the
// minute is served from the cache and raises again.
test "a capped batch entry raises with its answer, fresh and from the cache" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    var checked: usize = 0;
    for ([_][]const u8{ "a-capped-entry-raises-and-the-batch-returns", "a-capped-entry-cache-hit-raises-again" }) |name| {
        const case = data.value.batchCase(name);
        errdefer std.debug.print("{s}\n", .{name});
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        const serve = case.serve.?.object;
        for (case.input) |ip| {
            if (serve.get(ip)) |entry| {
                try harness.stub.route(try harness.stub.printed("/{s}", .{ip}), .ok(try corpus.json(harness.stub.arena.allocator(), entry)));
            } else {
                try harness.stub.routeLookup(ip);
            }
        }

        // Default retries: a capped entry must not be asked again.
        var client = try harness.client(.{});
        defer client.deinit();
        for (0..case.repeat orelse 1) |_| {
            var batch = try client.lookupBatch(case.input, .{});
            defer batch.deinit();

            for (case.expect.keys, batch.keys()) |want, got| {
                try std.testing.expectEqualStrings(want, got);
            }
            for (case.expect.errorKeys) |ip| {
                const failure = batch.get(ip).?.failed;
                try std.testing.expectEqualStrings(case.expect.errorKinds.?.object.get(ip).?.string, internetdata.kindName(failure.err));
                try expectRaised(case.expect.errorRaises.?.map.get(ip).?, failure.err, failure.diagnostics, name);
                const held = failure.diagnostics.result orelse {
                    std.debug.print("{s}: {s} carries no answer\n", .{ name, ip });
                    return error.TestExpectedEqual;
                };
                try std.testing.expectEqual(Call.address, std.meta.activeTag(held));
                const want = case.expect.errorResults.?.map.get(ip).?;
                for (want.present.map.keys(), want.present.map.values()) |member, expected| {
                    try corpus.expectPresent(held.address.value, member, expected);
                }
                checked += 1;
            }
            // Every entry that is not capped is answered.
            for (batch.keys(), batch.values()) |ip, entry| {
                if (serve.contains(ip)) continue;
                try std.testing.expectEqualStrings(ip, entry.ok.value.ip);
            }
        }
        std.testing.expectEqual(case.expect.httpRequests.?, harness.stub.callCount()) catch |err| {
            std.debug.print("{s}: requests\n", .{name});
            return err;
        };
    }
    // A corpus whose capped cases vanished would pass this test vacuously.
    try std.testing.expectEqual(3, checked);
}

test "two clients never share a cached answer" {
    const gpa = std.testing.allocator;
    const harness = try Harness.start(gpa);
    defer harness.deinit();
    try harness.stub.routeLookup("1.1.1.1");

    var first = try harness.client(.{ .api_key = "key-a" });
    defer first.deinit();
    var second = try harness.client(.{ .api_key = "key-b" });
    defer second.deinit();

    (try first.lookup("1.1.1.1")).deinit();
    (try second.lookup("1.1.1.1")).deinit();

    // Two keys can be on different plans and so entitled to different fields; a
    // shared cache would serve one of them the other's shape.
    try std.testing.expectEqual(2, harness.stub.callCount());
}

test "caching can be turned off" {
    const gpa = std.testing.allocator;
    const harness = try Harness.start(gpa);
    defer harness.deinit();
    try harness.stub.routeLookup("1.1.1.1");

    var client = try harness.client(.{ .cache = null });
    defer client.deinit();
    (try client.lookup("1.1.1.1")).deinit();
    (try client.lookup("1.1.1.1")).deinit();

    try std.testing.expectEqual(2, harness.stub.callCount());
}

test "every generated range is reachable through the predicate" {
    const data = try corpus.load(std.testing.allocator);
    defer data.deinit();

    for (data.value.bogons.v4) |cidr| {
        try std.testing.expect(internetdata.isBogon(cidr[0..std.mem.indexOfScalar(u8, cidr, '/').?]));
    }
    for (data.value.bogons.v6) |cidr| {
        try std.testing.expect(internetdata.isBogon(cidr[0..std.mem.indexOfScalar(u8, cidr, '/').?]));
    }
}

test "an error is classified by range and by Retry-After, never by an enumerated list" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    for (data.value.errors) |case| {
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        try routeFailure(harness, metadata_path, case);

        // A case that must not be retried gets retries anyway, and the request
        // count is what shows none was spent; a retryable one gets none, so it
        // surfaces rather than looping.
        var client = try harness.client(.{ .api_key = "key", .retries = if (case.expect.retryable) 0 else 2 });
        defer client.deinit();

        var diagnostics: internetdata.Diagnostics = .{};
        const err = failureOf(client.database().metadata("bogon_ip_v1", .{ .diagnostics = &diagnostics }), case.name);
        std.testing.expectEqual(1, harness.stub.callCount()) catch |e| {
            std.debug.print("{s}: retried\n", .{case.name});
            return e;
        };
        try expectCase(case, err, diagnostics);
    }
}

// The redirect endpoint reads a refusal through its own code path: the body of a
// 302 is never read, so a failure there classifies from the status and the
// envelope separately from the JSON calls above.
test "the download redirect classifies a refusal the same way" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    for (data.value.errors) |case| {
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        try routeFailure(harness, download_path, case);

        var client = try harness.client(.{ .api_key = "key", .retries = if (case.expect.retryable) 0 else 2 });
        defer client.deinit();

        var diagnostics: internetdata.Diagnostics = .{};
        const err = urlFailureOf(
            client.database().downloadUrl("bogon_ip_v1", .csvgz, .{ .diagnostics = &diagnostics }),
            gpa,
            case.name,
        );
        std.testing.expectEqual(1, harness.stub.callCount()) catch |e| {
            std.debug.print("{s}: retried\n", .{case.name});
            return e;
        };
        try expectCase(case, err, diagnostics);
    }
}

// An enum tag std.json does not know fails the WHOLE response, so a value the
// API adds after this release would take every older client down with it.
test "a closed set the API may extend still parses" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    const harness = try Harness.start(gpa);
    defer harness.deinit();
    const arena = harness.stub.arena.allocator();

    var body: std.ArrayList(u8) = .empty;
    try body.appendSlice(arena, "{\"databases\":[");
    var count: usize = 0;
    for (data.value.standings) |standing| {
        for (data.value.license_type) |license_type| {
            try appendFamily(arena, &body, count, standing, license_type);
            count += 1;
        }
    }
    // Not in any documented set, and the whole point: today's client has to keep
    // reading tomorrow's answer.
    try appendFamily(arena, &body, count, "provisional", "sublicense");
    count += 1;
    try body.appendSlice(arena, "]}");
    try harness.stub.route("/api/v2/database/list", .ok(body.items));

    var client = try harness.client(.{ .api_key = "key" });
    defer client.deinit();
    const catalog = try client.database().list(.{});
    defer catalog.deinit();

    try std.testing.expectEqual(count, catalog.value.len);
    try std.testing.expectEqualStrings("provisional", catalog.value[count - 1].standing);
    try std.testing.expectEqualStrings("sublicense", catalog.value[count - 1].license_type.?);
}

// Each case serves a value no published set holds, and the call hands it back
// as served: refusing one would break every installed copy the day the API
// adds a value.
test "a vocabulary value the API adds comes back as served" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    for (data.value.vocabulary.cases) |case| {
        errdefer std.debug.print("vocabulary case {s}\n", .{case.name});
        const harness = try Harness.start(gpa);
        defer harness.deinit();
        const arena = harness.stub.arena.allocator();
        const body = try corpus.json(arena, case.answer);
        var client = try harness.client(.{ .api_key = "key", .retries = 0 });
        defer client.deinit();

        if (std.mem.eql(u8, case.call, "myEntitlement")) {
            try harness.stub.route("/api/v1/entitlement", .ok(body));
            const answer = try client.myEntitlement();
            defer answer.deinit();
            try expectEvery(case, answer.value, null);
        } else if (std.mem.eql(u8, case.call, "listDatabases")) {
            try harness.stub.route("/api/v2/database/list", .ok(body));
            const answer = try client.database().list(.{});
            defer answer.deinit();
            try expectEvery(case, answer.value, "databases.");
        } else if (std.mem.eql(u8, case.call, "lookup")) {
            const target = case.target.?;
            try harness.stub.route(try harness.stub.printed("/{s}", .{target}), .ok(body));
            const answer = try client.lookup(target);
            defer answer.deinit();
            try expectEvery(case, answer.value, null);
        } else if (std.mem.eql(u8, case.call, "listDownloads")) {
            try harness.stub.route("/api/v2/database/downloads", .ok(body));
            const answer = try client.database().downloads(null, .{});
            defer answer.deinit();
            try expectEvery(case, answer.value, "downloads.");
        } else {
            std.debug.print("vocabulary case {s} calls {s}, which this suite does not know\n", .{ case.name, case.call });
            return error.TestExpectedEqual;
        }
    }
}

// The list calls hand back the list itself, so the wrapper's name is dropped
// from each path.
fn expectEvery(case: corpus.VocabularyCase, value: anytype, wrapper: ?[]const u8) !void {
    try std.testing.expect(case.expect.map.count() > 0);
    for (case.expect.map.keys(), case.expect.map.values()) |path, want| {
        const inner = if (wrapper) |prefix| blk: {
            if (!std.mem.startsWith(u8, path, prefix)) {
                std.debug.print("{s}: {s} does not start with {s}\n", .{ case.name, path, prefix });
                return error.TestExpectedEqual;
            }
            break :blk path[prefix.len..];
        } else path;
        try corpus.expectPath(value, inner, want);
    }
}

// A format is the one closed set that is an INPUT, so it IS an enum: a typo
// should not reach the wire to come back as a 400.
test "every documented format is one the client can ask for" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    const tags = std.meta.fieldNames(internetdata.Format);
    try std.testing.expectEqual(data.value.formats.len, tags.len);
    for (data.value.formats) |format| {
        const parsed = std.meta.stringToEnum(internetdata.Format, format) orelse {
            std.debug.print("the client cannot ask for the {s} format\n", .{format});
            return error.TestExpectedEqual;
        };
        try std.testing.expectEqualStrings(format, parsed.toString());
    }
}

// A database built for one customer is ABSENT from everybody else's listing
// rather than present with an `unlicensed` standing, so a client that fills in
// the gap from anywhere would be publishing a customer relationship.
test "the visibility contract holds, rule by rule" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();

    for (data.value.visibility.clientRules) |rule| {
        if (std.mem.eql(u8, rule, "listing-is-returned-as-served")) {
            try servedAsIs(gpa);
        } else if (std.mem.eql(u8, rule, "no-catalog-is-compiled-into-the-client")) {
            try nothingIsInvented(gpa);
        } else if (std.mem.eql(u8, rule, "a-listing-is-never-reused-across-clients")) {
            try neverReused(gpa);
        } else {
            std.debug.print("the corpus asks for a visibility rule this SDK does not assert: {s}\n", .{rule});
            return error.TestExpectedEqual;
        }
    }
}

/// The listing a caller reads is the one the server sent, in its order, with
/// nothing added and nothing dropped.
fn servedAsIs(gpa: std.mem.Allocator) !void {
    const harness = try Harness.start(gpa);
    defer harness.deinit();
    try harness.stub.route("/api/v2/database/list", .ok(
        \\{"databases":[
        \\ {"base":"bogon_ip","name":"Bogon IP","summary":"s","standing":"licensed","open":false,
        \\  "license_type":"standard","starts":"2026-09-04T18:04:26.431Z","expires":null,"renews_at":null,"notice_due_at":null,
        \\  "versions":[{"id":"bogon_ip_v1","version":1,"summary":"s","formats":["csvgz","mmdb"]}]},
        \\ {"base":"cdn_ip","name":"CDN IP","summary":"s","standing":"unlicensed","open":false,
        \\  "license_type":null,"starts":null,"expires":null,"renews_at":null,"notice_due_at":null,
        \\  "versions":[{"id":"cdn_ip_v1","version":1,"summary":"s","formats":["csvgz"]}]},
        \\ {"base":"tor_ip","name":"Tor IP","summary":"s","standing":"unlicensed","open":true,
        \\  "versions":[{"id":"tor_ip_v1","version":1,"summary":"s","formats":["csvgz"]}]}]}
    ));

    var client = try harness.client(.{ .api_key = "key" });
    defer client.deinit();
    const catalog = try client.database().list(.{});
    defer catalog.deinit();

    try std.testing.expectEqual(3, catalog.value.len);
    try std.testing.expectEqualStrings("bogon_ip", catalog.value[0].base);
    try std.testing.expectEqualStrings("cdn_ip", catalog.value[1].base);
    try std.testing.expectEqualStrings("tor_ip", catalog.value[2].base);
    // Not licensed, so no term and no license_type right. Null rather than a
    // stand-in value, which a caller could mistake for a grant.
    try std.testing.expect(catalog.value[1].license_type == null);
    try std.testing.expect(catalog.value[1].expires == null);
    try std.testing.expectEqualStrings("standard", catalog.value[0].license_type.?);
    // Sent as null above and left out entirely here. Both mean the same thing,
    // and neither may fall back to a value that reads as a grant.
    try std.testing.expect(catalog.value[2].license_type == null);
    try std.testing.expect(catalog.value[2].starts == null);
    try std.testing.expect(catalog.value[2].expires == null);
}

/// An empty listing comes back empty. Nothing in the library holds a catalog to
/// fall back on, so a family this key may not see has no way to appear.
fn nothingIsInvented(gpa: std.mem.Allocator) !void {
    const harness = try Harness.start(gpa);
    defer harness.deinit();
    try harness.stub.route("/api/v2/database/list", .ok("{\"databases\":[]}"));

    var client = try harness.client(.{ .api_key = "key" });
    defer client.deinit();
    const catalog = try client.database().list(.{});
    defer catalog.deinit();
    try std.testing.expectEqual(0, catalog.value.len);
}

/// Two keys can be licensed for two different sets, so an answer held for one is
/// not an answer for the other. Nothing is cached, per client or globally.
fn neverReused(gpa: std.mem.Allocator) !void {
    const harness = try Harness.start(gpa);
    defer harness.deinit();
    try harness.stub.route("/api/v2/database/list", .ok("{\"databases\":[]}"));

    var first = try harness.client(.{ .api_key = "key-a" });
    defer first.deinit();
    var second = try harness.client(.{ .api_key = "key-b" });
    defer second.deinit();

    (try first.database().list(.{})).deinit();
    (try second.database().list(.{})).deinit();
    (try first.database().list(.{})).deinit();

    const calls = harness.stub.seen();
    try std.testing.expectEqual(3, calls.len);
    try std.testing.expectEqualStrings("Bearer key-a", calls[0].authorization);
    try std.testing.expectEqualStrings("Bearer key-b", calls[1].authorization);
    try std.testing.expectEqualStrings("Bearer key-a", calls[2].authorization);
}

fn appendFamily(
    arena: std.mem.Allocator,
    body: *std.ArrayList(u8),
    index: usize,
    standing: []const u8,
    license_type: []const u8,
) !void {
    if (index > 0) {
        try body.append(arena, ',');
    }
    try body.print(arena,
        \\{{"base":"b{d}","name":"n","summary":"s","standing":"{s}","open":false,"license_type":"{s}",
        \\ "starts":null,"expires":null,"renews_at":null,"notice_due_at":null,
        \\ "versions":[{{"id":"b{d}_v1","version":1,"summary":"s","formats":["csvgz"]}}]}}
    , .{ index, standing, license_type, index });
}

fn routeFailure(harness: *Harness, path: []const u8, case: corpus.ErrorCase) !void {
    const arena = harness.stub.arena.allocator();
    var headers: std.ArrayList(Route.Header) = .empty;
    for (case.headers.map.keys(), case.headers.map.values()) |name, value| {
        try headers.append(arena, .{ .name = name, .value = value });
    }
    try harness.stub.route(path, .{
        .status = case.status,
        .body = try corpus.json(arena, case.body),
        .headers = try headers.toOwnedSlice(arena),
    });
}

fn expectCase(
    case: corpus.ErrorCase,
    err: internetdata.CallError,
    diagnostics: internetdata.Diagnostics,
) !void {
    std.testing.expectEqualStrings(case.expect.kind, internetdata.kindName(err)) catch |e| {
        std.debug.print("{s}: wrong kind\n", .{case.name});
        return e;
    };
    try std.testing.expectEqual(case.expect.retryable, internetdata.isRetryable(err));
    try std.testing.expectEqual(case.status, diagnostics.status.?);
    if (case.expect.message) |message| {
        try std.testing.expectEqualStrings(message, diagnostics.message());
    }
    if (case.expect.retryAfterSeconds) |seconds| {
        try std.testing.expectEqual(seconds, diagnostics.retry_after_s.?);
    }
}

fn failureOf(result: anytype, name: []const u8) internetdata.CallError {
    if (result) |answer| {
        answer.deinit();
        std.debug.panic("{s}: the call should have failed", .{name});
    } else |err| {
        return err;
    }
}

fn urlFailureOf(
    result: internetdata.CallError![]u8,
    gpa: std.mem.Allocator,
    name: []const u8,
) internetdata.CallError {
    if (result) |url| {
        gpa.free(url);
        std.debug.panic("{s}: the call should have failed", .{name});
    } else |err| {
        return err;
    }
}

// A raw `/`, `?` or `#` in a password ends the host early, and the API key
// would go to the host the login's name makes.
test "a password that ends the host early is refused as any unusable base URL is" {
    const gpa = std.testing.allocator;
    const data = try corpus.load(gpa);
    defer data.deinit();
    var threaded: std.Io.Threaded = .init(gpa, .{});
    defer threaded.deinit();

    for (data.value.baseUrlLogin.refused) |base_url| {
        errdefer std.debug.print("{s}\n", .{base_url});
        if (internetdata.Client.init(gpa, threaded.io(), .{ .api_key = "key", .base_url = base_url })) |built| {
            var client = built;
            client.deinit();
            return error.TestExpectedError;
        } else |err| try std.testing.expectEqual(error.InvalidBaseUrl, err);
    }
    for (data.value.baseUrlLogin.accepted) |base_url| {
        errdefer std.debug.print("{s}\n", .{base_url});
        var client = try internetdata.Client.init(gpa, threaded.io(), .{ .api_key = "key", .base_url = base_url });
        client.deinit();
    }
}
