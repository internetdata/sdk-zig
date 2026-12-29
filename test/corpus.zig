//! The shared conformance corpus, generated into testdata/ and
//! identical across every InternetData SDK. It is embedded rather than read at
//! run time so a missing or malformed one is a build failure.
//!
//! Field names here are the corpus's own, which is why some of them are
//! camelCase: they are matched against the JSON by name, and renaming one would
//! quietly stop asserting whatever it holds.

const std = @import("std");
const internetdata = @import("internetdata");

const Allocator = std.mem.Allocator;

const source = @embedFile("corpus");

pub const Corpus = struct {
    isBogon: []const BogonCase,
    ipv4Mapped: []const MappedCase,
    ipv6Spellings: []const SpellingCase,
    bogonResponse: BogonResponse,
    lookup: []const LookupCase,
    batch: []const BatchCase,
    bogons: Bogons,
    errors: []const ErrorCase,
    notAddresses: NotAddresses,
    retryAfter: RetryAfter,
    unreadable: Unreadable,
    /// The closed sets the API documents. They are pinned as DATA rather than
    /// modelled as Zig enums: an unknown tag fails the whole response to parse,
    /// so a value added after this release would break every older client.
    standings: []const []const u8,
    license_type: []const []const u8,
    formats: []const []const u8,
    visibility: Visibility,
    oauth: Oauth,
    vocabulary: Vocabulary,
    baseUrlLogin: BaseUrlLogin,

    pub fn batchCase(self: Corpus, name: []const u8) BatchCase {
        for (self.batch) |case| {
            if (std.mem.eql(u8, case.name, name)) {
                return case;
            }
        }
        std.debug.panic("the corpus has no batch case named {s}", .{name});
    }
};

pub const BaseUrlLogin = struct {
    refused: []const []const u8,
    accepted: []const []const u8,
};

pub const BogonCase = struct {
    ip: []const u8,
    expect: bool,
    why: []const u8,
};

pub const MappedCase = struct {
    ip: []const u8,
    carries: []const u8,
    expect: bool,
    why: []const u8,
};

/// One IPv6 address in the spellings a header can carry: `carries` is the text
/// the API answers it in, and the one every spelling is cached and sent as.
pub const SpellingCase = struct {
    carries: []const u8,
    ips: []const []const u8,
    why: []const u8,
};

/// What a bogon is answered with: `answer`, with the address filled in.
pub const BogonResponse = struct {
    why: []const u8,
    flagsFalse: []const []const u8,
    emptyObjects: []const []const u8,
    emptyLists: []const []const u8,
    answer: std.json.Value,
};

/// Text that is no address, and how a lookup refuses each.
pub const NotAddresses = struct {
    why: []const u8,
    expect: struct { kind: []const u8, retryable: bool, requests: usize, messageStarts: []const u8 },
    texts: []const []const u8,
};

/// `Retry-After` values a 429 can carry: `wait` is retried after the time given,
/// `backoff` asks for longer than a client can sleep, and `quota` is not a
/// value the header can hold.
pub const RetryAfter = struct {
    why: []const u8,
    status: u16,
    body: std.json.Value,
    cases: []const struct { value: []const u8, expect: []const u8 },
};

/// 200 bodies for a lookup: each control is an answer, each case is not.
pub const Unreadable = struct {
    why: []const u8,
    status: u16,
    expect: struct { kind: []const u8, retryable: bool },
    controls: []const Text,
    cases: []const Text,

    pub const Text = struct { name: []const u8, text: []const u8 };
};

/// One served answer: `call` is `lookup`, `lookupAsn` or `lookupDomain`, and
/// `target` the address, AS number or domain it is asked about.
pub const LookupCase = struct {
    name: []const u8,
    why: ?[]const u8 = null,
    call: []const u8,
    target: std.json.Value,
    status: u16,
    body: std.json.Value,
    /// How many times the call is made, one client for them all.
    repeat: ?u32 = null,
    expect: LookupExpect,
};

/// `objects` are present, as an object or a list, `empty` present and empty,
/// `absent` null, `absentIn` names the members absent inside an object that is
/// itself present, and `presentIn` gives each member of an object its value. A
/// case whose answer is capped has `raises` instead of an answer, and its
/// shape is `result`, read off the error's answer.
pub const LookupExpect = struct {
    present: std.json.ArrayHashMap(std.json.Value) = .{},
    objects: []const []const u8 = &.{},
    empty: []const []const u8 = &.{},
    absent: []const []const u8 = &.{},
    absentIn: std.json.ArrayHashMap([]const []const u8) = .{},
    presentIn: std.json.ArrayHashMap(std.json.ArrayHashMap(std.json.Value)) = .{},
    raises: ?Raises = null,
    result: ?Shape = null,
    httpRequests: ?usize = null,
};

/// What a call that raises must raise: the corpus's spelling of the kind, whether
/// it is worth retrying, the status the API answered, and the message.
pub const Raises = struct {
    kind: []const u8,
    retryable: bool,
    status: u16,
    message: []const u8,
};

/// What an answer must hold, in the terms of `LookupExpect`.
pub const Shape = struct {
    present: std.json.ArrayHashMap(std.json.Value) = .{},
    objects: []const []const u8 = &.{},
    empty: []const []const u8 = &.{},
    absent: []const []const u8 = &.{},
    absentIn: std.json.ArrayHashMap([]const []const u8) = .{},
    presentIn: std.json.ArrayHashMap(std.json.ArrayHashMap(std.json.Value)) = .{},
};

pub const BatchCase = struct {
    name: []const u8,
    why: ?[]const u8 = null,
    input: []const []const u8,
    repeat: ?u32 = null,
    /// An address to the body the stub serves as its entry, a full answer for
    /// the rest.
    serve: ?std.json.Value = null,
    expect: BatchExpect,
};

pub const BatchExpect = struct {
    keys: []const []const u8 = &.{},
    httpRequests: ?usize = null,
    bogonKeys: []const []const u8 = &.{},
    errorKeys: []const []const u8 = &.{},
    keyCount: ?usize = null,
    /// Address to the corpus's spelling of an error kind, as a JSON object.
    errorKinds: ?std.json.Value = null,
    /// Address to what its entry's error raises, and to the members of the
    /// answer that error carries.
    errorRaises: ?std.json.ArrayHashMap(Raises) = null,
    errorResults: ?std.json.ArrayHashMap(struct { present: std.json.ArrayHashMap(std.json.Value) }) = null,
};

pub const Bogons = struct {
    v4: []const []const u8,
    v6: []const []const u8,
};

pub const ErrorCase = struct {
    name: []const u8,
    why: ?[]const u8 = null,
    status: u16,
    headers: std.json.ArrayHashMap([]const u8) = .{},
    body: std.json.Value,
    expect: ErrorExpect,
};

pub const ErrorExpect = struct {
    kind: []const u8,
    retryable: bool,
    message: ?[]const u8 = null,
    retryAfterSeconds: ?u64 = null,
};

/// The `vocabulary` section: answers carrying a value no published closed set
/// holds, each handed back as served. `expect` maps a path through the
/// answer's wire names, a number indexing a list, to the value there.
pub const Vocabulary = struct {
    why: []const u8,
    cases: []const VocabularyCase,
};

pub const VocabularyCase = struct {
    name: []const u8,
    why: ?[]const u8 = null,
    call: []const u8,
    /// What a `lookup` case asks about.
    target: ?[]const u8 = null,
    answer: std.json.Value,
    expect: std.json.ArrayHashMap(std.json.Value),
};

/// Fails unless the value at `path` inside `value`, a typed answer, is the
/// JSON scalar `want`. A struct field is matched by its name, which is the
/// wire's, and a list by a decimal index.
pub fn expectPath(value: anytype, path: []const u8, want: std.json.Value) !void {
    var segments: [16][]const u8 = undefined;
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, path, '.');
    while (it.next()) |segment| : (count += 1) {
        segments[count] = segment;
    }
    return walk(@TypeOf(value), value, segments[0..count], path, want);
}

fn walk(comptime T: type, value: T, segments: []const []const u8, path: []const u8, want: std.json.Value) !void {
    if (segments.len == 0) {
        return expectScalar(T, value, want);
    }
    switch (@typeInfo(T)) {
        .optional => |optional| {
            const inner = value orelse {
                std.debug.print("{s}: absent on the way\n", .{path});
                return error.TestExpectedEqual;
            };
            return walk(optional.child, inner, segments, path, want);
        },
        .@"struct" => if (comptime !@hasField(T, "map")) {
            inline for (comptime std.meta.fieldNames(T)) |field_name| {
                if (std.mem.eql(u8, field_name, segments[0])) {
                    return walk(@FieldType(T, field_name), @field(value, field_name), segments[1..], path, want);
                }
            }
        },
        .pointer => |pointer| if (comptime pointer.size == .slice and pointer.child != u8) {
            const index = std.fmt.parseInt(usize, segments[0], 10) catch {
                std.debug.print("{s}: {s} is no index into a list\n", .{ path, segments[0] });
                return error.TestExpectedEqual;
            };
            if (index >= value.len) {
                std.debug.print("{s}: the list holds {d}\n", .{ path, value.len });
                return error.TestExpectedEqual;
            }
            return walk(pointer.child, value[index], segments[1..], path, want);
        },
        else => {},
    }
    std.debug.print("{s}: {s} is not a member the client models\n", .{ path, segments[0] });
    return error.TestExpectedEqual;
}

/// What a private database being ABSENT from a listing demands of a client.
/// Each rule is asserted by name in conformance.zig, and a rule this SDK does
/// not recognise fails rather than passing silently.
pub const Visibility = struct {
    why: []const u8,
    clientRules: []const []const u8,
};

/// The `oauth` section. `deferred` holds the authorization code flow's
/// vectors, whose form and retry cases join the main ones' loops.
pub const Oauth = struct {
    apex: struct { cases: []const ApexCase },
    endpoints: struct {
        metadata: Endpoint,
        deviceAuthorization: Endpoint,
        token: Endpoint,
        revoke: Endpoint,
    },
    noCredential: struct {
        apiKey: []const u8,
        forbiddenHeaders: []const []const u8,
        forbiddenQuery: []const []const u8,
    },
    forms: struct {
        contentType: []const u8,
        cases: []const FormCase,
    },
    responses: struct {
        metadata: []const ResponseCase,
        deviceAuthorization: []const ResponseCase,
        token: []const ResponseCase,
        revoke: []const Served,
    },
    errors: struct { cases: []const OauthErrorCase },
    retries: struct { cases: []const RetryCase },
    poll: struct { cases: []const PollCase },
    deferred: struct {
        pkce: struct {
            verifier: []const u8,
            challenge: []const u8,
            method: []const u8,
            generatedVerifierPattern: []const u8,
        },
        authorizationUrl: []const AuthorizationUrlCase,
        forms: []const FormCase,
        retries: []const RetryCase,
    },
    register: struct {
        endpoint: Endpoint,
        contentType: []const u8,
        bodies: struct { cases: []const struct { name: []const u8, args: RegisterArgs, body: std.json.Value } },
        refusals: struct { cases: []const struct { name: []const u8, args: RegisterArgs } },
        responses: struct { cases: []const ResponseCase },
        unreadable: struct { cases: []const Served },
        retries: []const struct { name: []const u8, args: RegisterArgs, responses: []const Served, expect: OauthExpect },
        errors: []const OauthErrorCase,
    },
};

pub const ApexCase = struct {
    baseUrl: []const u8,
    apex: []const u8,
};

pub const RegisterArgs = struct {
    redirectUris: []const []const u8,
    clientName: ?[]const u8 = null,
};

pub const AuthorizationUrlCase = struct {
    name: []const u8,
    baseUrl: []const u8,
    clientId: []const u8,
    redirectUri: []const u8,
    codeChallenge: []const u8,
    scope: ?[]const u8 = null,
    state: ?[]const u8 = null,
    resource: ?[]const u8 = null,
    expect: []const u8,
};

pub const Endpoint = struct { method: []const u8, path: []const u8 };

pub const OauthArgs = struct {
    clientId: ?[]const u8 = null,
    scope: ?[]const u8 = null,
    resource: ?[]const u8 = null,
    deviceCode: ?[]const u8 = null,
    refreshToken: ?[]const u8 = null,
    token: ?[]const u8 = null,
    code: ?[]const u8 = null,
    codeVerifier: ?[]const u8 = null,
    redirectUri: ?[]const u8 = null,
};

pub const FormCase = struct {
    name: []const u8,
    operation: []const u8,
    endpoint: []const u8,
    args: OauthArgs,
    fields: std.json.ArrayHashMap([]const u8),
};

/// One canned response: `body` is served as JSON, `rawBody` verbatim.
pub const Served = struct {
    name: []const u8 = "",
    status: u16,
    body: ?std.json.Value = null,
    rawBody: ?[]const u8 = null,

    pub fn text(self: Served, arena: Allocator) ![]const u8 {
        if (self.rawBody) |raw| {
            return raw;
        }
        return if (self.body) |value| json(arena, value) else "";
    }
};

pub const ResponseCase = struct {
    name: []const u8,
    status: u16,
    body: std.json.Value,
    expect: struct {
        present: std.json.ArrayHashMap(std.json.Value),
        absent: []const []const u8,
    },
};

pub const OauthErrorCase = struct {
    name: []const u8,
    status: u16,
    body: ?std.json.Value = null,
    rawBody: ?[]const u8 = null,
    expect: OauthExpect,

    pub fn served(self: OauthErrorCase) Served {
        return .{ .name = self.name, .status = self.status, .body = self.body, .rawBody = self.rawBody };
    }
};

/// A member left out of the corpus is not asserted, which `unstated` stands
/// for: JSON null is a stated absence, so it cannot double as "not said".
pub const unstated: std.json.Value = .{ .bool = false };

pub const OauthExpect = struct {
    type: ?[]const u8 = null,
    outcome: ?[]const u8 = null,
    errorCode: ?[]const u8 = null,
    errorDescription: std.json.Value = unstated,
    status: std.json.Value = unstated,
    kind: ?[]const u8 = null,
    retryable: ?bool = null,
    requests: ?usize = null,
    waits: []const i64 = &.{},
    token: ?std.json.ArrayHashMap(std.json.Value) = null,
};

pub const RetryCase = struct {
    name: []const u8,
    operation: []const u8,
    args: OauthArgs,
    responses: []const Served,
    expect: OauthExpect,
};

pub const PollCase = struct {
    name: []const u8,
    clientId: []const u8,
    device: internetdata.DeviceAuthorization,
    responses: []const Served,
    expect: OauthExpect,
};

/// The caller owns the arena, and every slice in the corpus lives in it.
///
/// Unknown fields are ignored, which is not optional: the corpus is shared by
/// every SDK and grows whenever any ONE of them needs a new case, so a strict
/// parse here turns another language's addition into a build failure in this
/// one. Zig is the only binding whose default is strict.
pub fn load(gpa: Allocator) !std.json.Parsed(Corpus) {
    return std.json.parseFromSlice(Corpus, gpa, source, .{
        .allocate = .alloc_always,
        .ignore_unknown_fields = true,
    });
}

/// A fixture body as the stub has to serve it.
pub fn json(arena: Allocator, value: std.json.Value) ![]const u8 {
    return std.fmt.allocPrint(arena, "{f}", .{std.json.fmt(value, .{})});
}

/// What one member of an answer is, in the terms the corpus asserts: absent
/// (not in your plan), a flag, a detail object or list that is empty or
/// populated, or any other value.
pub const Member = union(enum) {
    unknown,
    absent,
    flag: bool,
    empty_object,
    populated_object,
    empty_list,
    populated_list,
    scalar,
};

/// The member of `value`, a struct, whose wire name is `name`.
pub fn member(value: anytype, name: []const u8) Member {
    const T = @TypeOf(value);
    inline for (comptime std.meta.fieldNames(T)) |field_name| {
        if (std.mem.eql(u8, field_name, name)) {
            return stateOf(@FieldType(T, field_name), @field(value, field_name));
        }
    }
    return .unknown;
}

fn stateOf(comptime T: type, value: T) Member {
    return switch (@typeInfo(T)) {
        .bool => .{ .flag = value },
        .optional => |optional| if (value) |inner| stateOf(optional.child, inner) else .absent,
        .@"struct" => if (comptime @hasField(T, "map"))
            (if (value.map.count() == 0) .empty_object else .populated_object)
        else if (allNull(value)) .empty_object else .populated_object,
        .pointer => |pointer| if (pointer.child == u8)
            .scalar
        else if (value.len == 0) .empty_list else .populated_list,
        .int, .float => .scalar,
        else => .unknown,
    };
}

fn allNull(value: anytype) bool {
    inline for (comptime std.meta.fieldNames(@TypeOf(value))) |field_name| {
        const field = @field(value, field_name);
        // A required member, as the location's country is, is always there.
        if (comptime @typeInfo(@TypeOf(field)) != .optional) {
            return false;
        } else if (field != null) {
            return false;
        }
    }
    return true;
}

/// Fails unless the member of `value` named `name` is present and equal to
/// `want`, a JSON scalar.
pub fn expectPresent(value: anytype, name: []const u8, want: std.json.Value) !void {
    const T = @TypeOf(value);
    inline for (comptime std.meta.fieldNames(T)) |field_name| {
        if (std.mem.eql(u8, field_name, name)) {
            return expectScalar(@FieldType(T, field_name), @field(value, field_name), want);
        }
    }
    std.debug.print("{s} is not a member the client models\n", .{name});
    return error.TestExpectedEqual;
}

fn expectScalar(comptime T: type, got: T, want: std.json.Value) !void {
    switch (@typeInfo(T)) {
        .optional => |optional| {
            const inner = got orelse {
                std.debug.print("absent, expected {f}\n", .{std.json.fmt(want, .{})});
                return error.TestExpectedEqual;
            };
            return expectScalar(optional.child, inner, want);
        },
        .bool => return std.testing.expectEqual(want.bool, got),
        .int => return std.testing.expectEqual(want.integer, got),
        .float => return std.testing.expectEqual(switch (want) {
            .integer => |number| @as(f64, @floatFromInt(number)),
            else => want.float,
        }, got),
        .pointer => |pointer| {
            if (comptime pointer.size == .slice and pointer.child == u8) {
                return std.testing.expectEqualStrings(want.string, got);
            }
            if (comptime pointer.size == .slice) {
                try std.testing.expectEqual(want.array.items.len, got.len);
                for (want.array.items, got) |item, element| {
                    try expectScalar(pointer.child, element, item);
                }
                return;
            }
            std.debug.print("expected a scalar, found a {s}\n", .{@typeName(T)});
            return error.TestExpectedEqual;
        },
        else => {
            std.debug.print("expected a scalar, found a {s}\n", .{@typeName(T)});
            return error.TestExpectedEqual;
        },
    }
}

/// Fails unless every member `names` lists is absent inside the member of
/// `value` called `object`, which must itself be present.
pub fn expectAbsentIn(value: anytype, object: []const u8, names: []const []const u8) !void {
    const T = @TypeOf(value);
    inline for (comptime std.meta.fieldNames(T)) |field_name| {
        const Field = @FieldType(T, field_name);
        const Inner = switch (@typeInfo(Field)) {
            .optional => |optional| optional.child,
            else => Field,
        };
        if (comptime @typeInfo(Inner) == .@"struct") {
            if (std.mem.eql(u8, field_name, object)) {
                const inner: Inner = if (comptime Inner == Field) @field(value, field_name) else @field(value, field_name) orelse {
                    std.debug.print("{s} is absent, so nothing inside it can be asserted\n", .{object});
                    return error.TestExpectedEqual;
                };
                for (names) |name| {
                    std.testing.expectEqual(Member.absent, member(inner, name)) catch |err| {
                        std.debug.print("{s}.{s} must be ABSENT\n", .{ object, name });
                        return err;
                    };
                }
                return;
            }
        }
    }
    std.debug.print("{s} is not an object the client models\n", .{object});
    return error.TestExpectedEqual;
}

/// Fails unless every member `members` holds is present inside the member of
/// `value` called `object`, which must itself be present, with the value the
/// corpus gives it: a scalar or a list of them.
pub fn expectPresentIn(value: anytype, object: []const u8, members: std.json.ArrayHashMap(std.json.Value)) !void {
    const T = @TypeOf(value);
    inline for (comptime std.meta.fieldNames(T)) |field_name| {
        const Field = @FieldType(T, field_name);
        const Inner = switch (@typeInfo(Field)) {
            .optional => |optional| optional.child,
            else => Field,
        };
        if (comptime @typeInfo(Inner) == .@"struct") {
            if (std.mem.eql(u8, field_name, object)) {
                const inner: Inner = if (comptime Inner == Field) @field(value, field_name) else @field(value, field_name) orelse {
                    std.debug.print("{s} is absent, so nothing inside it can be asserted\n", .{object});
                    return error.TestExpectedEqual;
                };
                for (members.map.keys(), members.map.values()) |name, want| {
                    expectPresent(inner, name, want) catch |err| {
                        std.debug.print("{s}.{s} must be {f}\n", .{ object, name, std.json.fmt(want, .{}) });
                        return err;
                    };
                }
                return;
            }
        }
    }
    std.debug.print("{s} is not an object the client models\n", .{object});
    return error.TestExpectedEqual;
}

/// Whether two JSON values say the same thing: objects by key whatever the
/// order, and a whole number the same written as an integer or a float.
pub fn sameJson(a: std.json.Value, b: std.json.Value) bool {
    switch (a) {
        .null => return b == .null,
        .bool => |value| return b == .bool and b.bool == value,
        .integer, .float => {
            const left: f64 = if (a == .integer) @floatFromInt(a.integer) else a.float;
            const right: f64 = switch (b) {
                .integer => |number| @floatFromInt(number),
                .float => |number| number,
                else => return false,
            };
            return left == right;
        },
        .number_string => |text| return b == .number_string and std.mem.eql(u8, text, b.number_string),
        .string => |text| return b == .string and std.mem.eql(u8, text, b.string),
        .array => |items| {
            if (b != .array or b.array.items.len != items.items.len) return false;
            for (items.items, b.array.items) |left, right| {
                if (!sameJson(left, right)) return false;
            }
            return true;
        },
        .object => |object| {
            if (b != .object or b.object.count() != object.count()) return false;
            var it = object.iterator();
            while (it.next()) |entry| {
                const other = b.object.get(entry.key_ptr.*) orelse return false;
                if (!sameJson(entry.value_ptr.*, other)) return false;
            }
            return true;
        },
    }
}
