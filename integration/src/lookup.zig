//! The published library looking up addresses, an AS and a domain, keyless on
//! staging and on the suite's key on staging.
//!
//! Nothing here pins a field COUNT. What holds whatever the plan: the members
//! the spec requires are always there; a member a plan leaves out is ABSENT
//! rather than false, empty or zero, inside a shared object too; and a field the
//! key's answer serves that the keyless one does not is null in the keyless
//! result. The suite's key is on the free plan, whose organization usually has
//! the UTC day's full lookups spent, so a keyed lookup EITHER answers with
//! `cap_reached` false OR raises `QuotaExceeded` carrying the basics with
//! `cap_reached` true: each assertion is by relation to which, never a count.
//!
//! Keyless calls are budgeted at three for the whole suite (an address, an AS
//! and a domain, on staging, retries off): a keyless day spent is a 429.

const std = @import("std");
const internetdata = @import("internetdata");

const staging = @import("staging.zig");

const Rung = staging.Rung;

test "a keyless lookup answers every plan's members and leaves the paid ones out" {
    const gpa = std.testing.allocator;
    const rung = try Rung.on(gpa, staging.upstream, "", .{ .retries = 0 });
    defer rung.deinit();

    const result = try rung.client.lookup(staging.probe);
    defer result.deinit();
    std.debug.print("testing against {s}\n", .{staging.upstream});

    try std.testing.expect(!rung.proxy.carriedKey());
    try std.testing.expectEqualStrings(staging.probe, result.value.ip);
    try std.testing.expect(!result.value.is_bogon);
    try std.testing.expect(result.value.asn.asn > 0);
    try std.testing.expect(result.value.location.country.len == 2);
    try expectKeylessLookup(result.value, result.raw);
    try expectServedAsDecoded(gpa, result.raw, result.value);
    try std.testing.expectEqual(1, rung.proxy.seen().len);

    // The same address on the key, compared with the keyless answer just read: no
    // second keyless call.
    if (staging.key().len == 0) return;
    const keyed = try Rung.on(gpa, staging.upstream, staging.key(), .{});
    defer keyed.deinit();
    var diagnostics: internetdata.Diagnostics = .{};
    defer diagnostics.deinit();
    const wide = try lookupKeyed(&keyed.client, staging.probe, &diagnostics);
    defer wide.deinit();
    try std.testing.expect(keyed.proxy.carriedKey());

    const wide_served = try std.json.parseFromSlice(std.json.Value, gpa, wide.answer.raw, .{});
    defer wide_served.deinit();
    const narrow_served = try std.json.parseFromSlice(std.json.Value, gpa, result.raw, .{});
    defer narrow_served.deinit();
    for (wide_served.value.object.keys()) |field| {
        if (narrow_served.value.object.contains(field)) {
            continue;
        }
        const held = modelled(result.value, field);
        if (held.known and held.present) {
            std.debug.print("{s} is not in the keyless plan, so the result must not read as a value\n", .{field});
            return error.TestExpectedEqual;
        }
    }
}

test "a keyless AS and domain lookup leave the paid members out" {
    const gpa = std.testing.allocator;
    const rung = try Rung.on(gpa, staging.upstream, "", .{ .retries = 0 });
    defer rung.deinit();

    const network = try rung.client.lookupAsn(9009);
    defer network.deinit();
    try std.testing.expectEqual(9009, network.value.asn);
    try std.testing.expect(network.value.name.len > 0);
    const paid = .{ "type", "num_ips", "num_prefixes4", "num_prefixes6", "rpki_valid", "rpki_invalid" } ++
        .{ "rpki_not_found", "whois", "prefixes", "cap_reached" };
    inline for (paid) |name| {
        try expectAbsent("AS " ++ name, @field(network.value, name));
    }
    try expectServedAsDecoded(gpa, network.raw, network.value);

    const domain = try rung.client.lookupDomain("example.com");
    defer domain.deinit();
    try std.testing.expectEqualStrings("example.com", domain.value.domain);
    inline for (.{ "is_disposable", "dns", "ip_ranges", "disposable", "cap_reached" }) |name| {
        try expectAbsent("domain " ++ name, @field(domain.value, name));
    }
    try expectServedAsDecoded(gpa, domain.raw, domain.value);

    const calls = rung.proxy.seen();
    try std.testing.expectEqual(2, calls.len);
    try std.testing.expectEqualStrings("/asn/9009", calls[0].path);
    try std.testing.expectEqualStrings("/domain/example.com", calls[1].path);
}

test "myIp on the key answers or raises, and myEntitlement needs a key" {
    try staging.require();
    const gpa = std.testing.allocator;
    const rung = try Rung.start(gpa);
    defer rung.deinit();

    var diagnostics: internetdata.Diagnostics = .{};
    defer diagnostics.deinit();
    const mine: ?internetdata.Lookup = rung.client.myIpWith(.{ .diagnostics = &diagnostics }) catch |err| blk: {
        if (err != error.QuotaExceeded or diagnostics.result == null) return err;
        break :blk null;
    };
    defer if (mine) |answer| answer.deinit();
    try rung.assertKeyReachedTheWire();
    const answer = mine orelse diagnostics.result.?.address.*;
    try std.testing.expect(answer.value.ip.len > 0);
    try std.testing.expectEqual(@as(?bool, mine == null), answer.value.cap_reached);

    // A client with no key is refused by the entitlement call alone, which costs no lookup.
    const keyless = try Rung.on(gpa, staging.upstream, "", .{ .retries = 0 });
    defer keyless.deinit();
    var refused: internetdata.Diagnostics = .{};
    try std.testing.expectError(error.Unauthorized, keyless.client.myEntitlementWith(.{ .diagnostics = &refused }));
    try std.testing.expectEqual(@as(?u16, 401), refused.status);
    try std.testing.expectEqual(1, keyless.proxy.seen().len);
}

test "a bogon is answered without touching the network" {
    const gpa = std.testing.allocator;
    const rung = try Rung.on(gpa, staging.upstream, "", .{ .retries = 0 });
    defer rung.deinit();

    const result = try rung.client.lookup("10.0.0.1");
    defer result.deinit();

    try std.testing.expect(result.value.is_bogon);
    try std.testing.expect(internetdata.isBogon("10.0.0.1"));
    try std.testing.expect(rung.client.isBogon("10.0.0.1"));
    try std.testing.expectEqual(0, rung.proxy.seen().len);

    // Computed rather than served, so it carries every member whatever the
    // plan, the eight flags, `asn.type`, `company` and `abuse` among them, but
    // for `cap_reached` and `user_agent`, which describe a served answer, so both
    // are always null here and a bogon never raises.
    inline for (comptime std.meta.fieldNames(internetdata.Answer)) |name| {
        const marker = comptime std.mem.eql(u8, name, "cap_reached") or std.mem.eql(u8, name, "user_agent");
        const value = @field(result.value, name);
        if (comptime @typeInfo(@FieldType(internetdata.Answer, name)) == .optional) {
            if (!marker and value == null) {
                std.debug.print("{s} must be present on a bogon\n", .{name});
                return error.TestExpectedEqual;
            }
            if (marker and value != null) {
                std.debug.print("{s} must be null on a bogon\n", .{name});
                return error.TestExpectedEqual;
            }
        }
    }
    try std.testing.expect(result.value.asn.type != null);
    inline for (.{ "company", "abuse" }) |name| {
        const object = @field(result.value, name).?;
        inline for (comptime std.meta.fieldNames(@TypeOf(object))) |inner_name| {
            const inner = @field(object, inner_name);
            if (comptime @typeInfo(@TypeOf(inner)) == .optional) {
                if (inner == null) {
                    std.debug.print("{s}.{s} must be present on a bogon\n", .{ name, inner_name });
                    return error.TestExpectedEqual;
                }
            }
        }
    }
}

test "a batch without a key is refused once, and its bogon still answered" {
    const gpa = std.testing.allocator;
    const rung = try Rung.on(gpa, staging.upstream, "", .{ .cache = null, .retries = 0 });
    defer rung.deinit();

    // Two addresses on the wire: a keyless batch of one is answered as its lookup.
    var batch = try rung.client.lookupBatch(&.{ staging.probe, "8.8.8.8", "10.0.0.1" }, .{});
    defer batch.deinit();

    switch (batch.get("10.0.0.1").?) {
        .ok => |answer| try std.testing.expect(answer.value.is_bogon),
        .failed => return error.TestExpectedEqual,
    }
    switch (batch.get(staging.probe).?) {
        .ok => return error.TestExpectedError,
        .failed => |failure| {
            try std.testing.expectEqual(error.Unauthorized, failure.err);
            try std.testing.expectEqual(@as(?u16, 401), failure.diagnostics.status);
        },
    }
    // One request, never retried.
    try std.testing.expectEqual(1, rung.proxy.seen().len);
    try std.testing.expectEqualStrings("/batch", rung.proxy.seen()[0].path);
    try std.testing.expectEqual(std.http.Method.POST, rung.proxy.seen()[0].method);
}

test "the key reaches the wire, and its answer is full or raises as capped" {
    try staging.require();
    const gpa = std.testing.allocator;
    const rung = try Rung.on(gpa, staging.upstream, staging.key(), .{});
    defer rung.deinit();

    var diagnostics: internetdata.Diagnostics = .{};
    defer diagnostics.deinit();
    const outcome = try lookupKeyed(&rung.client, staging.probe, &diagnostics);
    defer outcome.deinit();
    const result = outcome.answer;
    try std.testing.expect(rung.proxy.carriedKey());

    // The organization's first lookups of the UTC day are answered in full, and
    // the rest with the basics, which raise: which half a run sees depends on
    // the day. The company and the abuse contact are in the full answers alone.
    const full = !outcome.raised;
    try std.testing.expectEqual(@as(?bool, !full), result.value.cap_reached);
    try std.testing.expectEqual(full, result.value.is_vpn != null);
    try std.testing.expectEqual(full, result.value.location.city != null);
    try std.testing.expectEqual(full, result.value.asn.type != null);
    try std.testing.expectEqual(full, result.value.company != null);
    try std.testing.expectEqual(full, result.value.abuse != null);
    try std.testing.expectEqual(full, std.mem.indexOf(u8, result.raw, "\"company\":") != null);
    try std.testing.expectEqual(full, std.mem.indexOf(u8, result.raw, "\"abuse\":") != null);
    inline for (.{ "is_bot", "is_carrier", "is_satellite", "is_ssh", "is_smtp", "is_web", "is_dns_resolver", "is_bittorrent" }) |name| {
        try std.testing.expectEqual(full, @field(result.value, name) != null);
    }
    if (outcome.raised) {
        // The raise says so on its own terms: status 200, and the answer is the basics.
        try std.testing.expectEqual(@as(?u16, 200), diagnostics.status);
        try std.testing.expectEqualStrings(
            "this organization's lookups with every field are used up; this answer has the basics",
            diagnostics.message(),
        );
        try std.testing.expect(!internetdata.isRetryable(error.QuotaExceeded));
    }
    try expectServedAsDecoded(gpa, result.raw, result.value);
}

test "the key's myEntitlement reports its plan" {
    try staging.require();
    const gpa = std.testing.allocator;
    const rung = try Rung.start(gpa);
    defer rung.deinit();

    const entitlement = try rung.client.myEntitlement();
    defer entitlement.deinit();
    try rung.assertKeyReachedTheWire();
    try staging.expectOneOf("tier", entitlement.value.plan.tier, &.{ "free", "starter", "scale", "max" });
    try std.testing.expect(entitlement.value.usage.requests >= 0);
}

test "a free-plan key's batch of two is refused as a bad request, once" {
    try staging.require();
    const gpa = std.testing.allocator;
    const rung = try Rung.on(gpa, staging.upstream, staging.key(), .{ .cache = null });
    defer rung.deinit();

    var batch = try rung.client.lookupBatch(&.{ staging.probe, "8.8.8.8" }, .{});
    defer batch.deinit();
    try rung.assertKeyReachedTheWire();

    for ([_][]const u8{ staging.probe, "8.8.8.8" }) |ip| {
        switch (batch.get(ip).?) {
            .ok => return error.TestExpectedError,
            .failed => |failure| {
                try std.testing.expectEqual(error.BadRequest, failure.err);
                try std.testing.expectEqual(@as(?u16, 402), failure.diagnostics.status);
            },
        }
    }
    // One request, never retried, carrying both addresses.
    try std.testing.expectEqual(1, rung.proxy.seen().len);
    try std.testing.expectEqualStrings("/batch", rung.proxy.seen()[0].path);
    try std.testing.expectEqual(2, rung.proxy.seen()[0].ips.len);
}

test "a free-plan key's batch of one is answered, or is its entry's raise" {
    try staging.require();
    const gpa = std.testing.allocator;
    const rung = try Rung.on(gpa, staging.upstream, staging.key(), .{ .cache = null });
    defer rung.deinit();

    var batch = try rung.client.lookupBatch(&.{staging.probe}, .{});
    defer batch.deinit();
    try rung.assertKeyReachedTheWire();

    switch (batch.get(staging.probe).?) {
        .ok => |answer| try std.testing.expectEqual(@as(?bool, false), answer.value.cap_reached),
        .failed => |failure| {
            // Spent for the day: the entry is the raise, holding the basics.
            try std.testing.expectEqual(error.QuotaExceeded, failure.err);
            try std.testing.expectEqual(@as(?u16, 200), failure.diagnostics.status);
            const held = failure.diagnostics.result orelse return error.TestExpectedEqual;
            try std.testing.expectEqual(@as(?bool, true), held.address.value.cap_reached);
        },
    }
}

/// What a keyed lookup came to: the call's own answer, to free, or the one its
/// `QuotaExceeded` carried in `diagnostics`, which the caller's `Diagnostics`
/// frees. A keyed lookup past the UTC day's full answers raises; any other
/// failure, or a raise carrying nothing, fails the test.
const Outcome = struct {
    answer: internetdata.Lookup,
    raised: bool,

    fn deinit(self: Outcome) void {
        if (!self.raised) self.answer.deinit();
    }
};

fn lookupKeyed(client: *internetdata.Client, address: []const u8, diagnostics: *internetdata.Diagnostics) !Outcome {
    if (client.lookupWith(address, .{ .diagnostics = diagnostics })) |answer| {
        return .{ .answer = answer, .raised = false };
    } else |err| {
        if (err != error.QuotaExceeded) return err;
        const held = diagnostics.result orelse return err;
        return .{ .answer = held.address.*, .raised = true };
    }
}

/// What the basics leave out of an address's answer, the paid members inside
/// its shared objects included, and `company` and `abuse` whole: every one reads
/// null, the eight flags, `asn.type` and the two objects too.
fn expectKeylessLookup(answer: internetdata.Answer, raw: []const u8) !void {
    inline for (.{
        "is_vpn",         "is_resproxy",     "is_dcproxy",    "is_mobproxy",  "is_pubproxy", "is_hosting",   "is_cdn",  "vpn",
        "resproxy",       "dcproxy",         "mobproxy",      "pubproxy",     "hosting",     "cdn",          "carrier", "satellite",
        "ssh",            "smtp",            "web",           "dns_resolver", "bittorrent",  "whois",        "rwhois",  "reverse_ip",
        "hosted_domains", "cap_reached",     "bot",           "is_bot",       "is_carrier",  "is_satellite", "is_ssh",  "is_smtp",
        "is_web",         "is_dns_resolver", "is_bittorrent", "company",      "abuse",
    }) |name| {
        try expectAbsent(name, @field(answer, name));
    }
    try expectAbsent("asn.type", answer.asn.type);
    const paid_location = .{ "region", "region_code", "city", "postal_code", "latitude", "longitude" } ++
        .{ "accuracy_radius", "geoname_id", "dma_code", "last_changed" };
    inline for (paid_location) |name| {
        try expectAbsent("location." ++ name, @field(answer.location, name));
    }
    // Said in `raw` too: the answer never carried them.
    try std.testing.expect(std.mem.indexOf(u8, raw, "\"company\"") == null);
    try std.testing.expect(std.mem.indexOf(u8, raw, "\"abuse\"") == null);
}

fn expectAbsent(comptime name: []const u8, value: anytype) !void {
    if (value != null) {
        std.debug.print("{s} must be ABSENT without a key\n", .{name});
        return error.TestExpectedEqual;
    }
}

/// Every top-level member the wire carried reached the result, which is what
/// makes a served `false` survive, and none the wire left out reads as a value.
/// A member the client does not model at all is the API moving ahead of the
/// pinned spec, not a drop.
fn expectServedAsDecoded(gpa: std.mem.Allocator, raw: []const u8, value: anytype) !void {
    const served = try std.json.parseFromSlice(std.json.Value, gpa, raw, .{});
    defer served.deinit();
    inline for (comptime std.meta.fieldNames(@TypeOf(value))) |name| {
        const held = @field(value, name);
        const present = if (comptime @typeInfo(@TypeOf(held)) == .optional) held != null else true;
        if (present != served.value.object.contains(name)) {
            std.debug.print("{s} was {s} on the wire and {s} in the result\n", .{
                name,
                if (served.value.object.contains(name)) "present" else "absent",
                if (present) "present" else "absent",
            });
            return error.TestExpectedEqual;
        }
    }
}

/// Whether the client holds a value for the WIRE name `field`, and whether that
/// name is one the client models at all.
fn modelled(answer: internetdata.Answer, field: []const u8) struct { known: bool, present: bool } {
    inline for (comptime std.meta.fieldNames(internetdata.Answer)) |name| {
        if (std.mem.eql(u8, name, field)) {
            const value = @field(answer, name);
            return .{
                .known = true,
                .present = if (comptime @typeInfo(@FieldType(internetdata.Answer, name)) == .optional) value != null else true,
            };
        }
    }
    return .{ .known = false, .present = false };
}
