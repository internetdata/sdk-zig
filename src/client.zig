const std = @import("std");

const entitlement_mod = @import("entitlement.zig");
const bogon = @import("bogon.zig");
const cache_mod = @import("cache.zig");
const database_mod = @import("database.zig");
const errors = @import("errors.zig");
const http = @import("http.zig");
const lookup_mod = @import("lookup.zig");
const oauth_mod = @import("oauth.zig");

const Allocator = std.mem.Allocator;
const CallError = errors.CallError;
const Diagnostics = errors.Diagnostics;
const Io = std.Io;
const Entitlement = entitlement_mod.Entitlement;
const AsnLookup = lookup_mod.AsnLookup;
const DomainLookup = lookup_mod.DomainLookup;
const Lookup = lookup_mod.Lookup;
const Parsed = std.json.Parsed;

/// The production API. Override it with `Options.base_url`. The database calls
/// answer here too; `oauth()` goes to the apex, `https://internetdata.io`.
pub const default_base_url = "https://api.internetdata.io";

/// The most addresses `POST /batch` takes in one call; a larger batch is sent
/// in chunks of this size.
const batch_max: usize = 1000;

/// The longest body `POST /batch` reads: a longer one is refused whole, with a
/// 413.
const batch_max_bytes: usize = 512 * 1024;

/// A batch's body before any entry is in it.
const batch_envelope = "{\"ips\":[],\"user_agents\":{}}";

pub const CacheOptions = struct {
    /// Maximum number of addresses held.
    max_entries: usize = 10_000,
    /// How long an answer stays fresh. An answer marked `cap_reached` stays a
    /// minute at most, and each hit raises `error.QuotaExceeded` again. One
    /// longer than `std.math.maxInt(i64)` nanoseconds, about 292 years, is kept
    /// as that.
    ttl: Io.Duration = .fromSeconds(60 * 60),
};

pub const Options = struct {
    /// Your API key: create a free one in the console at
    /// https://app.internetdata.io. A free key answers the basics on its
    /// organization's quota, and past the quota each lookup fails with
    /// `error.QuotaExceeded` until the quota resets. A paid plan answers more,
    /// `company` and `abuse` among them, at the volume you need
    /// (https://internetdata.io/pricing). A batch needs a key on a paid plan, and
    /// the database calls one carrying the `db.download` scope.
    /// `oauth()` never sends the key. The blanks around it are dropped.
    api_key: ?[]const u8 = null,
    /// Without a trailing slash, or with any number of them. `oauth()` goes to
    /// its host's apex: `api.` dropped, `api-<env>.` becoming `<env>.`, and any
    /// other base URL used as given. `init` refuses an `@` in the host or
    /// anywhere past it: a `/`, `?` or `#` written as it is in a login's password
    /// ends the host early, and the key would go to the host the user name spells.
    /// Write them in a password as `%2F`, `%3F` and `%23`, and any `@` but the
    /// login's own, one in a path included, as `%40`.
    base_url: []const u8 = default_base_url,
    /// Null disables caching, so every lookup of a non-bogon address is served.
    cache: ?CacheOptions = .{},
    /// Concurrent batch requests - chunks of up to 1000 addresses and 512 KB -
    /// during a batch.
    /// At least 1: `init` panics on 0, in every optimize mode.
    concurrency: usize = 8,
    /// Further attempts a transient failure gets.
    retries: u32 = 2,
    /// How long one attempt may take, from connecting to the last byte of the
    /// answer; a timeout is `error.Network`, so it is retried, and each retry
    /// gets the whole bound again. A database transfer is bounded only until its
    /// response head, so a download is never cut off. Must be positive and at
    /// most `std.math.maxInt(i64)` nanoseconds, about 292 years, which `init`
    /// asserts.
    timeout: Io.Duration = .fromSeconds(30),
};

/// Per-call overrides for one request. Anything left null falls back to the
/// client's setting.
pub const CallOptions = struct {
    retries: ?u32 = null,
    /// This call's own `Options.timeout`, longer or shorter. One that is not
    /// positive, or is longer than `std.math.maxInt(i64)` nanoseconds, fails
    /// the call with `error.BadRequest` before anything is sent or answered, a
    /// bogon and a cached answer included.
    timeout: ?Io.Duration = null,
    /// Filled in with the status, the wait and the API's own explanation, or a
    /// database refusal's result code, when the call fails. A Zig error carries
    /// no payload, so this is how the detail behind one is reached.
    diagnostics: ?*Diagnostics = null,
    /// One build of the database, as a `database.updated` webhook names it
    /// (`20261105.0t53s5`), so the file is the one whose `sha256` the webhook
    /// carries. Read by `downloadUrl`, `download` and `downloadBytes` alone;
    /// null or empty is the build that is live. A build is kept 7 days; past
    /// that the call fails with `error.BadRequest` and the result code
    /// `BUILD_GONE` in `diagnostics`.
    build: ?[]const u8 = null,
    /// The `User-Agent` header of the request you are deciding on, sent as
    /// `user_agent`. On a paid plan that includes it, the answer then carries
    /// `user_agent`: the agent it names, and whether the address bears that out.
    /// Read by `lookupWith` and `myIpWith`; `lookupAsnWith`, `lookupDomainWith`
    /// and `myEntitlementWith` refuse one with `error.BadRequest` before
    /// anything is sent. Empty is none; a longer one than the API reads (1024
    /// bytes) is still sent, and the API reads its start. A lookup's answer is
    /// cached and shared on the address and this agent together, apart from the
    /// address's plain answer and from another agent's. A bogon is answered
    /// locally and carries none.
    user_agent: ?[]const u8 = null,
};

/// Per-call overrides for one batch.
///
/// `concurrency` lives here and not on `CallOptions`, so passing it to a
/// single lookup does not compile rather than being accepted and ignored.
pub const BatchOptions = struct {
    retries: ?u32 = null,
    /// Bounds each chunk's attempt, as `Options.timeout` does. One that is not
    /// positive, or is longer than `std.math.maxInt(i64)` nanoseconds, fails
    /// every address with `error.BadRequest` before anything is sent or
    /// answered, bogons and cached answers included.
    timeout: ?Io.Duration = null,
    /// Batch requests - chunks of up to 1000 addresses and 512 KB - in flight for
    /// THIS batch only, so one large batch does not need a second client to widen
    /// it.
    /// Zero refuses the whole batch: every address fails with
    /// `error.BadRequest` before any request is sent.
    concurrency: ?usize = null,
    /// Each address's `User-Agent`, keyed by the address exactly as it is
    /// given in `ips`, sent as `user_agents` only in a request where some
    /// address carries one. Each answer is cached and shared on its address and
    /// its agent together, as a lookup's is. An empty agent is none, and a
    /// bogon carries none. Read only during the call; the map stays yours.
    user_agents: std.StringHashMapUnmanaged([]const u8) = .empty,
};

/// A client for the InternetData API: lookups of an address, an AS or a domain,
/// and the licensed databases, downloaded as CSV.GZ or MMDB.
///
/// Everything it returns is allocated with the allocator passed to `init` and
/// is owned by the caller: a `Lookup` and a `Batch` each carry a `deinit`, the
/// catalog calls return a `std.json.Parsed` that owns its arena, and
/// `downloadUrl` and `downloadBytes` return slices to free.
///
/// Safe to share between concurrent tasks. Do NOT copy it after `init`: like
/// `std.http.Client`, it holds intrusive lists that point at themselves.
///
/// The cache holds address lookups alone, and is per instance and never
/// global: two clients holding different API keys are on different plans and
/// entitled to different fields, so a shared cache would serve one of them the
/// other's shape. Nothing else is cached: an AS or a domain is asked each time,
/// and what an organization may download depends on the key, so a listing held
/// from one client is not an answer for another.
pub const Client = struct {
    gpa: Allocator,
    io: Io,
    transport: http.Transport,
    cache: ?cache_mod.Cache,
    concurrency: usize,
    retries: u32,
    timeout: Io.Duration,

    pub const InitError = Allocator.Error || error{InvalidBaseUrl};

    /// `io` is the same `std.Io` implementation the rest of your program uses;
    /// `std.Io.Threaded` is the usual one, and a batch is only as concurrent as
    /// the implementation you pass here allows.
    ///
    /// `gpa` must be thread-safe if `lookupBatch` is ever called on an `io` that
    /// runs tasks in parallel, since the workers allocate their own answers.
    /// The general purpose allocators in `std.heap` are.
    pub fn init(gpa: Allocator, io: Io, options: Options) InitError!Client {
        // No batch could run on it. `InitError` is public and cannot grow without a major, and an assert is
        // compiled out under ReleaseFast, so this panics.
        if (options.concurrency == 0) @panic("InternetData: concurrency must be at least 1");
        std.debug.assert(http.validTimeout(options.timeout));

        const base_url = std.mem.trimEnd(u8, options.base_url, "/");
        const uri = std.Uri.parse(base_url) catch return error.InvalidBaseUrl;
        const host = uri.host orelse return error.InvalidBaseUrl;
        if (http.strayAt(base_url, host)) {
            return error.InvalidBaseUrl;
        }

        const owned_base_url = try gpa.dupe(u8, base_url);
        errdefer gpa.free(owned_base_url);
        const oauth_base_url = try http.oauthBaseUrl(gpa, base_url);
        errdefer gpa.free(oauth_base_url);

        // Bearer only. The API also accepts X-Api-Key and ?apikey=; a key
        // belongs in one header, not in a query string a proxy will log.
        // The blanks around a key, a file's newline among them, are no part of
        // it, and a key of blanks alone is no key. That is what an unset
        // environment variable or CI secret interpolates to, and `Bearer ` with
        // nothing behind it is never what anyone meant - the API would reject
        // it, but as an unauthorized request rather than as the anonymous one
        // intended. A control character left inside is refused by every call
        // that would send it.
        const key = std.mem.trim(u8, options.api_key orelse "", " \t\r\n");
        const authorization = if (key.len == 0) null else try std.fmt.allocPrint(gpa, "Bearer {s}", .{key});
        errdefer if (authorization) |value| gpa.free(value);

        var cache: ?cache_mod.Cache = null;
        if (options.cache) |settings| {
            std.debug.assert(settings.max_entries > 0);
            std.debug.assert(settings.ttl.nanoseconds > 0);
            cache = .init(gpa, settings.max_entries, settings.ttl);
        }

        return .{
            .gpa = gpa,
            .io = io,
            .transport = .{
                .http = .{ .allocator = gpa, .io = io },
                .base_url = .of(owned_base_url),
                .oauth_base_url = .of(oauth_base_url),
                .authorization = if (authorization) |value| .of(value) else null,
            },
            .cache = cache,
            .concurrency = options.concurrency,
            .retries = options.retries,
            .timeout = options.timeout,
        };
    }

    pub fn deinit(self: *Client) void {
        self.transport.deinit();
        self.gpa.free(self.transport.base_url.slice());
        self.gpa.free(self.transport.oauth_base_url.slice());
        if (self.transport.authorization) |value| {
            self.gpa.free(value.slice());
        }
        if (self.cache) |*cache| {
            cache.deinit();
        }
        self.* = undefined;
    }

    /// Whether an address is answered locally rather than served. Exposed here
    /// so the check is reachable from the client you already hold; the free
    /// `internetdata.isBogon` is the same function.
    pub fn isBogon(_: *Client, ip: []const u8) bool {
        return bogon.isBogon(ip);
    }

    /// What every database says about one address, as much as your plan shows.
    /// The caller owns the result and must `deinit` it.
    ///
    /// A bogon is answered locally and never reaches the network. Everything
    /// else is served, then cached for this client. An IPv6 address is cached
    /// and sent in its canonical text (RFC 5952), so its spellings are one entry
    /// and one request, and an IPv4-mapped one is the IPv4 address it carries. A
    /// string that is not an IP address fails with `error.BadRequest` before
    /// anything is sent: `lookupAsn` and `lookupDomain` take an AS and a domain.
    pub fn lookup(self: *Client, ip: []const u8) CallError!Lookup {
        return self.lookupWith(ip, .{});
    }

    /// `lookup`, with this call's own retry budget and timeout, and somewhere to
    /// put the detail behind a failure.
    ///
    /// A key past its organization's quota is refused with a 429, which fails the
    /// call with `error.QuotaExceeded`, never retried. An answer with
    /// `cap_reached` true (none is today), fresh or cached, is not returned
    /// either: the call fails with `error.QuotaExceeded`, status 200, and
    /// `diagnostics` holds the answer as `result.address`. No option turns it
    /// off. A bogon never raises it.
    pub fn lookupWith(self: *Client, ip: []const u8, options: CallOptions) CallError!Lookup {
        return refuseCapped(lookup_mod.Answer, try self.lookupServed(ip, options), options.diagnostics);
    }

    fn lookupServed(self: *Client, ip: []const u8, options: CallOptions) CallError!Lookup {
        var scratch: Diagnostics = .{};
        const diag = options.diagnostics orelse &scratch;
        diag.reset();

        // Checked before a bogon or a cached answer, which need no request:
        // an earlier release answered both with any timeout at all.
        const timeout = options.timeout orelse self.timeout;
        try http.checkTimeout(diag, timeout);
        // Judged, cached and sent as the address it carries.
        var buffer: [bogon.max_carried_len]u8 = undefined;
        const carried = bogon.carried(ip, &buffer);
        // The API answers an AS or a domain at this same path, in a shape no
        // address lookup can read, so anything else is refused before it is sent.
        if (!bogon.isAddress(carried)) {
            diag.setMessage("not an IP address: look up an AS with lookupAsn, and a domain with lookupDomain");
            return error.BadRequest;
        }
        if (bogon.isBogon(carried)) {
            return lookup_mod.bogonLookup(self.gpa, carried);
        }
        const agent = options.user_agent orelse "";
        const cache = if (self.cache) |*cache| cache else return self.serve(carried, carried, options, timeout, diag, null);
        // Cached and shared on the address and the agent together.
        const key = try pairKey(self.gpa, carried, agent);
        defer if (key.ptr != carried.ptr) self.gpa.free(key);
        // Callers that miss at the same moment share one request: the first
        // leads it under its own options, the rest wait for its answer or its
        // failure. One whose leader was canceled asks again.
        while (true) {
            switch (try cache.claim(self.io, key, self.gpa)) {
                .hit => |cached| {
                    defer self.gpa.free(cached);
                    return self.parse(cached, diag);
                },
                .lead => |flight| return self.serve(carried, key, options, timeout, diag, flight),
                .wait => |flight| switch (try self.waitFor(cache, flight, diag)) {
                    .served => |body| {
                        defer self.gpa.free(body);
                        return self.parse(body, diag);
                    },
                    .failed => |failure| {
                        diag.* = failure.diagnostics;
                        return failure.err;
                    },
                    .abandoned => continue,
                },
            }
        }
    }

    /// Asks the API about one address, landing what it gets on the flight it
    /// leads under `key`, if any: an answer is cached, and a failure reaches
    /// every waiter.
    fn serve(
        self: *Client,
        carried: []const u8,
        key: []const u8,
        options: CallOptions,
        timeout: Io.Duration,
        diag: *Diagnostics,
        flight: ?*cache_mod.Cache.Flight,
    ) CallError!Lookup {
        var canceled = false;
        const result = self.ask(carried, options, timeout, diag, &canceled) catch |err| {
            if (flight) |led| {
                self.cache.?.land(self.io, key, led, if (canceled)
                    .abandoned
                else
                    .{ .failed = .{ .err = err, .diagnostics = diag.* } });
            }
            return err;
        };
        if (flight) |led| {
            self.cache.?.land(self.io, key, led, .{ .served = result.raw });
        }
        return result;
    }

    fn ask(
        self: *Client,
        carried: []const u8,
        options: CallOptions,
        timeout: Io.Duration,
        diag: *Diagnostics,
        canceled: *bool,
    ) CallError!Lookup {
        var path: std.ArrayList(u8) = .empty;
        defer path.deinit(self.gpa);
        try path.append(self.gpa, '/');
        try http.appendEncoded(self.gpa, &path, carried);

        var slot: [1]http.Transport.Param = undefined;
        const attempt: AddressAttempt = .{
            .client = self,
            .path = path.items,
            .query = agentQuery(options.user_agent, &slot),
            .timeout = timeout,
            .diag = diag,
            .canceled = canceled,
        };
        return http.retrying(Lookup, self.io, options.retries orelse self.retries, diag, canceled, attempt, AddressAttempt.run);
    }

    /// Waits for another caller's request. A waiter canceled meanwhile returns
    /// at once, as a canceled request does, and leaves the request to its
    /// leader.
    fn waitFor(self: *Client, cache: *cache_mod.Cache, flight: *cache_mod.Cache.Flight, diag: *Diagnostics) CallError!cache_mod.Cache.Landing {
        return cache.wait(self.io, flight, self.gpa) catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            error.Canceled => {
                self.io.recancel();
                diag.setMessage("the lookup was canceled");
                return error.Network;
            },
        };
    }

    /// What every database says about one autonomous system, as much as your
    /// plan shows. The caller owns the result and must `deinit` it.
    ///
    /// The number is sent as given, and an AS no database knows is answered
    /// with its number and empty values. Never cached, and never batched.
    pub fn lookupAsn(self: *Client, asn: u32) CallError!AsnLookup {
        return self.lookupAsnWith(asn, .{});
    }

    /// `lookupAsn`, with this call's own retry budget and timeout, and
    /// somewhere to put the detail behind a failure. An answer with
    /// `cap_reached` true raises `error.QuotaExceeded` as `lookupWith`'s does,
    /// its answer in `diagnostics` as `result.asn`.
    pub fn lookupAsnWith(self: *Client, asn: u32, options: CallOptions) CallError!AsnLookup {
        var scratch: Diagnostics = .{};
        const diag = options.diagnostics orelse &scratch;
        diag.reset();
        try refuseAgent(options, diag, "lookupAsn");

        var buffer: [16]u8 = undefined;
        const Attempt = LookupAttempt(lookup_mod.AsnAnswer);
        const attempt: Attempt = .{
            .client = self,
            .path = std.fmt.bufPrint(&buffer, "/asn/{d}", .{asn}) catch unreachable,
            .timeout = options.timeout orelse self.timeout,
            .diag = diag,
        };
        const served = try http.retrying(AsnLookup, self.io, options.retries orelse self.retries, diag, null, attempt, Attempt.run);
        return refuseCapped(lookup_mod.AsnAnswer, served, options.diagnostics);
    }

    /// What every database says about one domain, as much as your plan shows.
    /// The caller owns the result and must `deinit` it.
    ///
    /// The domain is sent as given, percent-encoded into the path. The API
    /// answers it lowercase and an internationalized name under its punycode
    /// spelling, and refuses one it cannot read as `error.BadRequest`. Never
    /// cached, and never batched.
    pub fn lookupDomain(self: *Client, domain: []const u8) CallError!DomainLookup {
        return self.lookupDomainWith(domain, .{});
    }

    /// `lookupDomain`, with this call's own retry budget and timeout, and
    /// somewhere to put the detail behind a failure. An answer with
    /// `cap_reached` true raises `error.QuotaExceeded` as `lookupWith`'s does,
    /// its answer in `diagnostics` as `result.domain`.
    pub fn lookupDomainWith(self: *Client, domain: []const u8, options: CallOptions) CallError!DomainLookup {
        var scratch: Diagnostics = .{};
        const diag = options.diagnostics orelse &scratch;
        diag.reset();
        try refuseAgent(options, diag, "lookupDomain");

        var path: std.ArrayList(u8) = .empty;
        defer path.deinit(self.gpa);
        try path.appendSlice(self.gpa, "/domain/");
        // Bare, "." and ".." name another path.
        if (std.mem.eql(u8, domain, ".") or std.mem.eql(u8, domain, "..")) {
            try path.appendSlice(self.gpa, if (domain.len == 1) "%2E" else "%2E%2E");
        } else {
            try http.appendEncoded(self.gpa, &path, domain);
        }

        const Attempt = LookupAttempt(lookup_mod.DomainAnswer);
        const attempt: Attempt = .{
            .client = self,
            .path = path.items,
            .timeout = options.timeout orelse self.timeout,
            .diag = diag,
        };
        const served = try http.retrying(DomainLookup, self.io, options.retries orelse self.retries, diag, null, attempt, Attempt.run);
        return refuseCapped(lookup_mod.DomainAnswer, served, options.diagnostics);
    }

    /// Looks up the address this client is calling from. The caller owns the
    /// result and must `deinit` it.
    ///
    /// The same answer `lookup` would give for that address, counted the same
    /// against your quota. The address is the one our edge observed, so a
    /// call made through a proxy or a VPN reports the exit it left through -
    /// usually the point of asking.
    ///
    /// Deliberately NOT cached, with a `user_agent` or without. The cache is
    /// keyed by address, and which address this is IS the question: a machine
    /// that moves between networks would otherwise be told where it used to be.
    pub fn myIp(self: *Client) CallError!Lookup {
        return self.myIpWith(.{});
    }

    /// `myIp`, with this call's own retry budget and timeout, and somewhere to
    /// put the detail behind a failure. An answer with `cap_reached` true
    /// raises `error.QuotaExceeded` as `lookupWith`'s does.
    pub fn myIpWith(self: *Client, options: CallOptions) CallError!Lookup {
        var scratch: Diagnostics = .{};
        const diag = options.diagnostics orelse &scratch;
        diag.reset();

        var slot: [1]http.Transport.Param = undefined;
        const attempt: AddressAttempt = .{
            .client = self,
            .path = "/myip",
            .query = agentQuery(options.user_agent, &slot),
            .timeout = options.timeout orelse self.timeout,
            .diag = diag,
        };
        const served = try http.retrying(Lookup, self.io, options.retries orelse self.retries, diag, null, attempt, AddressAttempt.run);
        return refuseCapped(lookup_mod.Answer, served, options.diagnostics);
    }

    /// What this client's key is entitled to, and how much of it has been used.
    /// The caller owns the answer and must `deinit` it.
    ///
    /// Named for what it answers rather than `me`, which sits one letter from
    /// `myIp` and means something quite different: one is which address you are
    /// calling FROM, the other is what the key you are calling WITH may spend.
    ///
    /// It needs an API key: without one the call fails with `error.Unauthorized`.
    ///
    /// Usage counts against the organization's quota, from `window_start` to
    /// `window_end`, and it is the same number a lookup is gated on.
    /// `hard_limit` is where answers stop (on a free key, the quota); null
    /// means never, the normal state of a paid plan with no overage cap, which
    /// is not the same as zero.
    ///
    /// Deliberately NOT cached: the whole point is what has been spent, and a
    /// cached answer is a wrong one within seconds of the next request.
    pub fn myEntitlement(self: *Client) CallError!Parsed(Entitlement) {
        return self.myEntitlementWith(.{});
    }

    /// `myEntitlement`, with this call's own retry budget and timeout, and
    /// somewhere to put the detail behind a failure.
    pub fn myEntitlementWith(self: *Client, options: CallOptions) CallError!Parsed(Entitlement) {
        var scratch: Diagnostics = .{};
        const diag = options.diagnostics orelse &scratch;
        diag.reset();
        try refuseAgent(options, diag, "myEntitlement");

        return http.getParsed(Entitlement, &self.transport, self.gpa, self.io, .{
            .path = "/api/v1/entitlement",
            .retries = options.retries orelse self.retries,
            .timeout = options.timeout orelse self.timeout,
            .diagnostics = diag,
        });
    }

    /// Looks up many addresses in as few requests as possible. The caller owns
    /// the batch and must `deinit` it.
    ///
    /// Bogons are answered locally and cached answers are reused; everything
    /// else goes to `POST /batch` in chunks of up to 1000 addresses and 512 KB,
    /// with at most `concurrency` chunks in flight. An entry too long for any
    /// request is sent alone, and the API's refusal of it is that entry's error
    /// alone. Keyed by address rather than
    /// positional, so duplicates in the input collapse to a single entry and the
    /// caller never has to line two lists up. Keys are in the order the
    /// addresses were first seen. An address that fails carries its error as its
    /// value, so one bad entry cannot lose the rest of the answers: the API
    /// reports a per-entry failure with the status the single lookup would have
    /// answered, and a chunk that fails as a whole marks every address in it.
    /// The batch endpoint needs a paid plan: a free key's request of two or
    /// more fails with `BadRequest` (HTTP 402). A request of one address is
    /// answered as its lookup would be. An address the quota did not cover is
    /// that entry's `error.QuotaExceeded`, a 429 the API puts in the batch's
    /// `errors`, never retried.
    ///
    /// An entry whose answer has `cap_reached` true (none does today), fresh or
    /// cached, is that entry's `error.QuotaExceeded` too, status 200, never
    /// retried: its `diagnostics.result.address` holds its answer, and the batch
    /// returns with every other entry answered.
    pub fn lookupBatch(
        self: *Client,
        ips: []const []const u8,
        options: BatchOptions,
    ) Allocator.Error!Batch {
        var batch: Batch = .{ .gpa = self.gpa };
        errdefer batch.deinit();
        // A concurrency of zero, or a timeout no attempt can meet, refuses every
        // address, a bogon and a cached answer included: an earlier release
        // still answered those two with an impossible timeout.
        var refusal: ?Batch.Failure = null;
        if (options.concurrency) |n| if (n == 0) {
            var failure: Batch.Failure = .{ .err = error.BadRequest };
            failure.diagnostics.setMessage("concurrency must be at least 1");
            refusal = failure;
        };
        const timeout = options.timeout orelse self.timeout;
        if (refusal == null and !http.validTimeout(timeout)) {
            var failure: Batch.Failure = .{ .err = error.BadRequest };
            failure.err = http.refuseTimeout(&failure.diagnostics, timeout);
            refusal = failure;
        }
        // An address is judged, cached and sent as the address it carries, once
        // however many of its spellings were asked. `carried[i]` is that address
        // for entry i, and an entry whose carried address an earlier one already
        // has is a follower, given its own copy of that entry's answer once the
        // batch is done.
        var carried: std.ArrayList([]const u8) = .empty;
        defer carried.deinit(self.gpa);
        // `agents[i]` is entry i's agent, empty for none, and `pairs[i]` what its
        // answer is cached and shared under: the address and that agent.
        var agents: std.ArrayList([]const u8) = .empty;
        defer agents.deinit(self.gpa);
        var pairs: std.ArrayList([]const u8) = .empty;
        defer pairs.deinit(self.gpa);
        var owned: std.ArrayList([]const u8) = .empty;
        defer {
            for (owned.items) |text| {
                self.gpa.free(text);
            }
            owned.deinit(self.gpa);
        }
        var leaders: std.StringHashMapUnmanaged(usize) = .empty;
        defer leaders.deinit(self.gpa);
        var followers: std.ArrayList(Follower) = .empty;
        defer followers.deinit(self.gpa);
        // The indexes of the entries that go to the API; a bogon or a cached
        // answer is filled in here and never sent.
        var pending: std.ArrayList(usize) = .empty;
        defer pending.deinit(self.gpa);
        // A request keys `user_agents` by address, so it holds each address once:
        // an address already going out under another agent (two spellings of
        // one address, each with its own) is asked on its own after the chunks.
        var chunked: std.StringHashMapUnmanaged(void) = .empty;
        defer chunked.deinit(self.gpa);
        var alone: std.ArrayList(usize) = .empty;
        defer alone.deinit(self.gpa);
        // With a cache, every address is boarded before a chunk is built, so a
        // lookup arriving meanwhile waits for this batch rather than asking
        // again. `led[i]` is the flight entry i leads until its chunk lands it;
        // an address someone else is already asking about waits for them.
        var led: std.ArrayList(?*Flight) = .empty;
        defer led.deinit(self.gpa);
        var waits: std.ArrayList(Wait) = .empty;
        defer waits.deinit(self.gpa);
        // Whatever ends the batch early, no one is left waiting on it.
        errdefer if (self.cache) |*cache| {
            for (led.items, 0..) |maybe, index| if (maybe) |flight| {
                cache.land(self.io, pairs.items[index], flight, .abandoned);
            };
            for (waits.items) |wait| if (wait.flight) |flight| {
                cache.leave(self.io, flight);
            };
        };
        for (ips) |ip| {
            if (batch.entries.contains(ip)) {
                continue;
            }
            const key = try self.gpa.dupe(u8, ip);
            {
                errdefer self.gpa.free(key);
                try batch.entries.put(self.gpa, key, .{ .failed = .{ .err = error.Network } });
            }
            const index = batch.entries.count() - 1;
            try led.append(self.gpa, null);
            var buffer: [bogon.max_carried_len]u8 = undefined;
            const text = bogon.carried(key, &buffer);
            const address = if (text.ptr == key.ptr) key else blk: {
                const copy = try self.gpa.dupe(u8, text);
                errdefer self.gpa.free(copy);
                try owned.append(self.gpa, copy);
                break :blk copy;
            };
            try carried.append(self.gpa, address);
            const agent = options.user_agents.get(key) orelse "";
            try agents.append(self.gpa, agent);
            const pair = try pairKey(self.gpa, address, agent);
            if (pair.ptr != address.ptr) {
                errdefer self.gpa.free(pair);
                try owned.append(self.gpa, pair);
            }
            try pairs.append(self.gpa, pair);
            const leader = try leaders.getOrPut(self.gpa, pair);
            if (leader.found_existing) {
                try followers.append(self.gpa, .{ .index = index, .leader = leader.value_ptr.* });
                continue;
            }
            leader.value_ptr.* = index;
            if (refusal) |failure| {
                batch.entries.values()[index] = .{ .failed = failure };
                continue;
            }
            if (bogon.isBogon(address)) {
                batch.entries.values()[index] = .{ .ok = try lookup_mod.bogonLookup(self.gpa, address) };
                continue;
            }
            // No JSON body can carry it, and it is no address: its own error,
            // never that of the addresses sent beside it.
            if (!std.unicode.utf8ValidateSlice(address)) {
                var diag: Diagnostics = .{};
                diag.setMessage("the address is not UTF-8, so it is no IP address");
                batch.entries.values()[index] = .{ .failed = .{ .err = error.BadRequest, .diagnostics = diag } };
                continue;
            }
            if (chunked.contains(address)) {
                try alone.append(self.gpa, index);
                continue;
            }
            try pending.ensureUnusedCapacity(self.gpa, 1);
            try chunked.ensureUnusedCapacity(self.gpa, 1);
            if (self.cache) |*cache| {
                try waits.ensureUnusedCapacity(self.gpa, 1);
                switch (try cache.claim(self.io, pair, self.gpa)) {
                    .hit => |cached| {
                        defer self.gpa.free(cached);
                        var diag: Diagnostics = .{};
                        batch.entries.values()[index] = if (self.parse(cached, &diag)) |answer|
                            try self.entryOf(answer)
                        else |err|
                            .{ .failed = .{ .err = err, .diagnostics = diag } };
                        continue;
                    },
                    .wait => |flight| {
                        waits.appendAssumeCapacity(.{ .index = index, .flight = flight });
                        continue;
                    },
                    .lead => |flight| led.items[index] = flight,
                }
            }
            pending.appendAssumeCapacity(index);
            chunked.putAssumeCapacity(address, {});
        }
        if (pending.items.len > 0) {
            try self.sendChunks(&batch, carried.items, agents.items, pairs.items, led.items, pending.items, options);
        }
        for (waits.items) |*wait| {
            const flight = wait.flight.?;
            wait.flight = null;
            batch.entries.values()[wait.index] = try self.answerWait(flight, carried.items[wait.index], agents.items[wait.index], options);
        }
        for (alone.items) |index| {
            batch.entries.values()[index] = try self.lookupEntry(carried.items[index], agents.items[index], options);
        }
        try self.answerFollowers(batch.entries.values(), followers.items);
        return batch;
    }

    fn sendChunks(
        self: *Client,
        batch: *Batch,
        keys: []const []const u8,
        agents: []const []const u8,
        pairs: []const []const u8,
        flights: []?*Flight,
        pending: []const usize,
        options: BatchOptions,
    ) Allocator.Error!void {
        var ends: std.ArrayList(usize) = .empty;
        defer ends.deinit(self.gpa);
        try chunkEnds(self.gpa, keys, agents, pending, &ends);
        var work: Work = .{
            .client = self,
            .keys = keys,
            .agents = agents,
            .pairs = pairs,
            .entries = batch.entries.values(),
            .flights = flights,
            .pending = pending,
            .ends = ends.items,
            .next_chunk = .init(0),
            .retries = options.retries,
            .timeout = options.timeout,
        };
        const limit = options.concurrency orelse self.concurrency;
        const workers = @min(limit, ends.items.len);
        const helpers = try self.gpa.alloc(Io.Future(void), workers - 1);
        defer self.gpa.free(helpers);

        // The caller is the last worker, so the batch still completes on an Io
        // that cannot give us a second task. Peak in-flight requests is the
        // number of workers, because each one holds at most one request.
        var spawned: usize = 0;
        while (spawned < helpers.len) : (spawned += 1) {
            helpers[spawned] = self.io.concurrent(runWorker, .{&work}) catch break;
        }
        runWorker(&work);
        for (helpers[0..spawned]) |*helper| {
            _ = helper.await(self.io);
        }
    }

    /// The entry for an address another caller was already asking about: its
    /// answer, or its failure. One whose leader was canceled is asked again.
    fn answerWait(self: *Client, flight: *Flight, address: []const u8, agent: []const u8, options: BatchOptions) Allocator.Error!Batch.Entry {
        var diag: Diagnostics = .{};
        const landing = self.waitFor(&self.cache.?, flight, &diag) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .failed = .{ .err = err, .diagnostics = diag } },
        };
        switch (landing) {
            .served => |body| {
                defer self.gpa.free(body);
                const answer = self.parse(body, &diag) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => return .{ .failed = .{ .err = err, .diagnostics = diag } },
                };
                return self.entryOf(answer);
            },
            .failed => |failure| return .{ .failed = .{ .err = failure.err, .diagnostics = failure.diagnostics } },
            .abandoned => return self.lookupEntry(address, agent, options),
        }
    }

    /// The entry for an address asked on its own, under the batch's options.
    fn lookupEntry(self: *Client, address: []const u8, agent: []const u8, options: BatchOptions) Allocator.Error!Batch.Entry {
        var diag: Diagnostics = .{};
        const answer = self.lookupWith(address, .{
            .retries = options.retries,
            .timeout = options.timeout,
            .user_agent = agent,
            .diagnostics = &diag,
        }) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .failed = .{ .err = err, .diagnostics = diag } },
        };
        return .{ .ok = answer };
    }

    /// The entry for a served answer: `ok`, or for one with `cap_reached` true the
    /// `error.QuotaExceeded` that holds it, as a lookup raises it.
    fn entryOf(self: *Client, answer: Lookup) Allocator.Error!Batch.Entry {
        _ = self;
        var diag: Diagnostics = .{};
        const kept = refuseCapped(lookup_mod.Answer, answer, &diag) catch |err| switch (err) {
            error.QuotaExceeded => return .{ .failed = .{ .err = err, .diagnostics = diag } },
            error.OutOfMemory => return error.OutOfMemory,
        };
        return .{ .ok = kept };
    }

    /// Ends the flight an entry leads, if it leads one.
    fn landEntry(self: *Client, work: *Work, index: usize, outcome: cache_mod.Cache.Outcome) void {
        const flight = work.flights[index] orelse return;
        work.flights[index] = null;
        self.cache.?.land(self.io, work.pairs[index], flight, outcome);
    }

    /// Gives each address asked under a second spelling of a carried address
    /// the answer the first spelling got. Every entry owns its `Lookup`, so a
    /// served answer is parsed again from its body and a bogon, which has none,
    /// is made again.
    fn answerFollowers(self: *Client, entries: []Batch.Entry, followers: []const Follower) Allocator.Error!void {
        for (followers) |follower| {
            entries[follower.index] = switch (entries[follower.leader]) {
                // Each entry owns what its diagnostics hold, so a capped leader's
                // answer is read again from its body, and raised again.
                .failed => |failure| if (failure.diagnostics.result) |held| blk: {
                    var diag: Diagnostics = .{};
                    const copy = self.parse(held.address.raw, &diag) catch |err| switch (err) {
                        error.OutOfMemory => return error.OutOfMemory,
                        else => break :blk .{ .failed = .{ .err = err, .diagnostics = diag } },
                    };
                    break :blk try self.entryOf(copy);
                } else .{ .failed = failure },
                .ok => |answer| if (answer.raw.len == 0)
                    .{ .ok = try lookup_mod.bogonLookup(self.gpa, answer.value.ip) }
                else blk: {
                    var diag: Diagnostics = .{};
                    break :blk if (self.parse(answer.raw, &diag)) |copy|
                        .{ .ok = copy }
                    else |err| switch (err) {
                        error.OutOfMemory => return error.OutOfMemory,
                        else => .{ .failed = .{ .err = err, .diagnostics = diag } },
                    };
                },
            };
        }
    }

    /// One `POST /batch`, mapped back onto the addresses it was asked about. A
    /// chunk-level failure - the call refused, the transport failing, the
    /// retries exhausted - becomes every address's error, exactly as it would
    /// have been had each been looked up alone.
    fn lookupChunk(self: *Client, work: *Work, indexes: []const usize) void {
        var diag: Diagnostics = .{};
        self.postChunk(work, indexes, &diag) catch |err| {
            for (indexes) |index| {
                work.entries[index] = .{ .failed = .{ .err = err, .diagnostics = diag } };
                self.landEntry(work, index, .{ .failed = .{ .err = err, .diagnostics = diag } });
            }
        };
    }

    fn postChunk(self: *Client, work: *Work, indexes: []const usize, diag: *Diagnostics) CallError!void {
        var addresses: std.ArrayList([]const u8) = .empty;
        defer addresses.deinit(self.gpa);
        // Keyed by the address as `ips` sends it, the address a spelling carries
        // included.
        var agents: std.json.ArrayHashMap([]const u8) = .{};
        defer agents.deinit(self.gpa);
        var repaired: std.heap.ArenaAllocator = .init(self.gpa);
        defer repaired.deinit();
        for (indexes) |index| {
            try addresses.append(self.gpa, work.keys[index]);
            const agent = work.agents[index];
            if (agent.len == 0) continue;
            try agents.map.put(self.gpa, work.keys[index], try sentAgent(repaired.allocator(), agent));
        }
        // `user_agents` goes only with a chunk where some address carries one,
        // never empty or null.
        const request_body = if (agents.map.count() == 0)
            try std.json.Stringify.valueAlloc(self.gpa, .{ .ips = addresses.items }, .{})
        else
            try std.json.Stringify.valueAlloc(self.gpa, .{ .ips = addresses.items, .user_agents = agents }, .{});
        defer self.gpa.free(request_body);

        const attempt: ChunkAttempt = .{
            .client = self,
            .body = request_body,
            .timeout = work.timeout orelse self.timeout,
            .diag = diag,
        };
        const retries = work.retries orelse self.retries;
        var parsed = try http.retrying(Parsed(std.json.Value), self.io, retries, diag, null, attempt, ChunkAttempt.run);
        defer parsed.deinit();
        const results = member(parsed.value, "results");
        const failures = member(parsed.value, "errors");
        for (indexes) |index| {
            work.entries[index] = try self.entryFor(work, index, results, failures);
        }
    }

    /// One address's entry from the two maps of a batch answer. A served answer
    /// is re-encoded on its own, so the entry's `raw` and the cache hold exactly
    /// what a single lookup would have.
    fn entryFor(
        self: *Client,
        work: *Work,
        index: usize,
        results: ?std.json.ObjectMap,
        failures: ?std.json.ObjectMap,
    ) Allocator.Error!Batch.Entry {
        const ip = work.keys[index];
        if (results) |served| {
            if (served.get(ip)) |value| {
                const encoded = try std.json.Stringify.valueAlloc(self.gpa, value, .{});
                defer self.gpa.free(encoded);
                var diag: Diagnostics = .{};
                const answer = self.parse(encoded, &diag) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => {
                        diag.status = 200;
                        self.landEntry(work, index, .{ .failed = .{ .err = err, .diagnostics = diag } });
                        return .{ .failed = .{ .err = err, .diagnostics = diag } };
                    },
                };
                self.landEntry(work, index, .{ .served = encoded });
                return self.entryOf(answer);
            }
        }
        if (failures) |failed| {
            if (failed.get(ip)) |value| {
                const failure = entryFailure(value);
                self.landEntry(work, index, .{ .failed = .{ .err = failure.err, .diagnostics = failure.diagnostics } });
                return .{ .failed = failure };
            }
        }
        var failure: Batch.Failure = .{ .err = error.ServerError };
        failure.diagnostics.status = 200;
        // A batch sends what it is given, which a visitor may have written, so
        // only an address is named, and no zoned one: a zone holds any text.
        const named = bogon.isAddress(ip) and std.mem.indexOfScalar(u8, ip, '%') == null;
        var text: [Diagnostics.max_message_len]u8 = undefined;
        failure.diagnostics.setMessage(if (named)
            std.fmt.bufPrint(&text, "the batch answer did not include {s}", .{ip}) catch unreachable
        else
            "the batch answer did not include this address");
        self.landEntry(work, index, .{ .failed = .{ .err = failure.err, .diagnostics = failure.diagnostics } });
        return .{ .failed = failure };
    }

    /// The licensed database downloads, for keys carrying the `db.download`
    /// scope.
    pub fn database(self: *Client) database_mod.DatabaseApi {
        return .{ .client = self };
    }

    /// Signing a person in with the OAuth device flow, so a program on their
    /// own machine can be handed one of their API keys. These requests never
    /// carry this client's API key, so a client built without one works.
    pub fn oauth(self: *Client) oauth_mod.OauthApi {
        return .{ .client = self };
    }

    fn parse(self: *Client, body: []const u8, diag: *Diagnostics) CallError!Lookup {
        return parseAs(lookup_mod.Answer, self.gpa, body, diag);
    }
};

/// What a batch answers: one entry per distinct address, in the order the
/// addresses were first seen.
pub const Batch = struct {
    gpa: Allocator,
    entries: std.StringArrayHashMapUnmanaged(Entry) = .empty,

    pub const Entry = union(enum) {
        ok: Lookup,
        failed: Failure,
    };

    /// A failure carries its own diagnostics, so one bad address in a batch
    /// still explains itself, and a capped entry holds its answer in
    /// `diagnostics.result`, freed with the batch.
    pub const Failure = struct {
        err: CallError,
        diagnostics: Diagnostics = .{},
    };

    pub fn deinit(self: *Batch) void {
        for (self.entries.keys()) |key| {
            self.gpa.free(key);
        }
        for (self.entries.values()) |entry| {
            switch (entry) {
                .ok => |answer| answer.deinit(),
                .failed => |failure| {
                    var diagnostics = failure.diagnostics;
                    diagnostics.deinit();
                },
            }
        }
        self.entries.deinit(self.gpa);
        self.* = undefined;
    }

    pub fn get(self: *const Batch, ip: []const u8) ?Entry {
        return self.entries.get(ip);
    }

    /// The addresses, in the order they were first seen.
    pub fn keys(self: *const Batch) []const []const u8 {
        return self.entries.keys();
    }

    pub fn values(self: *const Batch) []const Entry {
        return self.entries.values();
    }

    pub fn count(self: *const Batch) usize {
        return self.entries.count();
    }
};

const AddressAttempt = LookupAttempt(lookup_mod.Answer);

/// One request for a lookup-shaped answer and the read of it, which
/// `http.retrying` repeats: a body that is not a `T` is retried like a 5xx.
fn LookupAttempt(comptime T: type) type {
    return struct {
        client: *Client,
        path: []const u8,
        query: []const http.Transport.Param = &.{},
        timeout: Io.Duration,
        diag: *Diagnostics,
        canceled: ?*bool = null,

        fn run(self: @This()) CallError!lookup_mod.Served(T) {
            const body = try http.send(&self.client.transport, self.client.gpa, self.client.io, .{
                .path = self.path,
                .query = self.query,
                .retries = 0,
                .timeout = self.timeout,
                .diagnostics = self.diag,
                .canceled = self.canceled,
            });
            defer self.client.gpa.free(body);
            return parseAs(T, self.client.gpa, body, self.diag);
        }
    };
}

/// A served answer, or the retried `error.ServerError` for a body that is not
/// one.
fn parseAs(comptime T: type, gpa: Allocator, body: []const u8, diag: *Diagnostics) CallError!lookup_mod.Served(T) {
    return lookup_mod.parseServed(T, gpa, body) catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.Malformed => {
            diag.setMessage("the answer was not a lookup response");
            return error.ServerError;
        },
    };
}

/// One `POST /batch` and the read of its answer, which `http.retrying`
/// repeats. An answer holding neither map cannot be read as a whole and is
/// retried like a 5xx; one entry that cannot be read is that address's error
/// alone, never retried.
const ChunkAttempt = struct {
    client: *Client,
    body: []const u8,
    timeout: Io.Duration,
    diag: *Diagnostics,

    fn run(self: ChunkAttempt) CallError!Parsed(std.json.Value) {
        const gpa = self.client.gpa;
        const body = try http.send(&self.client.transport, gpa, self.client.io, .{
            .method = .POST,
            .path = "/batch",
            .body = self.body,
            .retries = 0,
            .timeout = self.timeout,
            .diagnostics = self.diag,
        });
        defer gpa.free(body);

        // Every string is copied, since the body is freed before the entries
        // are read.
        const parsed = std.json.parseFromSlice(std.json.Value, gpa, body, .{
            .allocate = .alloc_always,
        }) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                self.diag.setMessage("the answer was not a batch response");
                return error.ServerError;
            },
        };
        if (member(parsed.value, "results") == null and member(parsed.value, "errors") == null) {
            parsed.deinit();
            self.diag.setMessage("the answer was not a batch response");
            return error.ServerError;
        }
        return parsed;
    }
};

/// A batch entry whose carried address an earlier entry was asked under.
const Follower = struct {
    index: usize,
    leader: usize,
};

const Flight = cache_mod.Cache.Flight;

/// An address a batch waits for someone else's request about. The flight is
/// let go of once waited for.
const Wait = struct {
    index: usize,
    flight: ?*Flight,
};

const Work = struct {
    client: *Client,
    /// What each entry is sent as: the address it carries.
    keys: []const []const u8,
    /// Each entry's agent, empty for none.
    agents: []const []const u8,
    /// What each entry's answer is cached and shared under.
    pairs: []const []const u8,
    entries: []Batch.Entry,
    /// The flight each entry leads, until its chunk lands it.
    flights: []?*Flight,
    /// The indexes of the entries still to be answered, chunked by position.
    pending: []const usize,
    /// Where each chunk ends in `pending`.
    ends: []const usize,
    next_chunk: std.atomic.Value(usize),
    retries: ?u32,
    timeout: ?Io.Duration,
};

/// Each worker takes the next chunk until there are none left, so in-flight
/// requests never exceed the worker count and a slow chunk cannot leave a
/// worker idle. Every entry is written by exactly one worker, at its own index.
fn runWorker(work: *Work) void {
    while (true) {
        const chunk = work.next_chunk.fetchAdd(1, .monotonic);
        if (chunk >= work.ends.len) {
            return;
        }
        const from = if (chunk == 0) 0 else work.ends[chunk - 1];
        work.client.lookupChunk(work, work.pending[from..work.ends[chunk]]);
    }
}

/// Cuts `pending` into requests, noting where each ends: after `batch_max`
/// addresses, or sooner where one more would take the body past
/// `batch_max_bytes`. An entry too long to fit alone goes alone.
fn chunkEnds(
    gpa: Allocator,
    keys: []const []const u8,
    agents: []const []const u8,
    pending: []const usize,
    ends: *std.ArrayList(usize),
) Allocator.Error!void {
    var repaired: std.heap.ArenaAllocator = .init(gpa);
    defer repaired.deinit();
    var count: usize = 0;
    var bytes: usize = batch_envelope.len;
    for (pending, 0..) |index, at| {
        const address = jsonLen(keys[index]);
        // Its text and a comma in `ips`, and the text again beside its agent in
        // `user_agents`.
        var entry = address + 1;
        if (agents[index].len > 0) {
            _ = repaired.reset(.retain_capacity);
            entry += address + jsonLen(try sentAgent(repaired.allocator(), agents[index])) + 2;
        }
        if (count == batch_max or (count > 0 and bytes + entry > batch_max_bytes)) {
            try ends.append(gpa, at);
            count = 0;
            bytes = batch_envelope.len;
        }
        count += 1;
        bytes += entry;
    }
    try ends.append(gpa, pending.len);
}

/// The bytes `text` takes in a JSON body, quotes and escapes included, counted
/// without building it.
fn jsonLen(text: []const u8) usize {
    var buffer: [64]u8 = undefined;
    var counter: Io.Writer.Discarding = .init(&buffer);
    // A discarding writer cannot fail.
    std.json.Stringify.value(text, .{}, &counter.writer) catch unreachable;
    return @intCast(counter.fullCount());
}

/// `agent` as a batch sends it. std writes a string that is not UTF-8 as an array
/// of numbers, which refuses the whole body, and a visitor writes any byte in a
/// `User-Agent`: each such byte goes as U+FFFD.
fn sentAgent(arena: Allocator, agent: []const u8) Allocator.Error![]const u8 {
    if (std.unicode.utf8ValidateSlice(agent)) return agent;
    return std.fmt.allocPrint(arena, "{f}", .{std.unicode.fmtUtf8(agent)});
}

/// `served`, or `error.QuotaExceeded` when it carries `cap_reached` true: the
/// answer moves into `diag`, which a caller then owns, as `result`; without a
/// `Diagnostics` it is freed. Status 200, never
/// retried, which is why this runs after the retries. A bogon and any other
/// answer without the flag pass.
fn refuseCapped(comptime T: type, served: lookup_mod.Served(T), diag: ?*Diagnostics) error{ QuotaExceeded, OutOfMemory }!lookup_mod.Served(T) {
    if (!(served.value.cap_reached orelse false)) return served;
    const sink = diag orelse {
        served.deinit();
        return error.QuotaExceeded;
    };
    // The box lives in the answer's own arena, so freeing the answer frees it.
    // Not an `errdefer`: the raise below is an error return too.
    const box = served.arena.allocator().create(lookup_mod.Served(T)) catch |err| {
        served.deinit();
        return err;
    };
    box.* = served;
    sink.deinit();
    sink.status = 200;
    sink.setMessage(errors.capped_message);
    sink.result = switch (T) {
        lookup_mod.Answer => .{ .address = box },
        lookup_mod.AsnAnswer => .{ .asn = box },
        lookup_mod.DomainAnswer => .{ .domain = box },
        else => @compileError("no capped result for " ++ @typeName(T)),
    };
    return error.QuotaExceeded;
}

/// The AS, domain and entitlement calls take no `user_agent`, as the spec gives
/// them none, so one is refused with `error.BadRequest` before anything is
/// sent: dropped, it would leave the caller expecting a verdict the answer
/// never carries. An empty agent is none, as on a lookup.
fn refuseAgent(options: CallOptions, diag: *Diagnostics, comptime call: []const u8) error{BadRequest}!void {
    const agent = options.user_agent orelse return;
    if (agent.len == 0) return;
    diag.setMessage(call ++ " takes no user agent");
    return error.BadRequest;
}

/// The `user_agent` query parameter, or none for no agent or an empty one,
/// which the API reads as none. Set by hand rather than checked against the
/// spec's 1024: the API reads the start of a longer one and answers.
/// `slot` holds it, since a slice of a literal here would die with this call.
fn agentQuery(agent: ?[]const u8, slot: *[1]http.Transport.Param) []const http.Transport.Param {
    const given = agent orelse return &.{};
    if (given.len == 0) return &.{};
    slot[0] = .{ .name = "user_agent", .value = given };
    return slot;
}

/// What an answer is cached and shared under: `address` itself where it comes
/// with no agent and holds no space, and otherwise a copy the caller frees. A
/// zone can hold any text, so the copy opens with a space, which no key that is
/// an address alone holds, and says how long the address is, so that no two
/// addresses and agents spell one key.
fn pairKey(gpa: Allocator, address: []const u8, agent: []const u8) Allocator.Error![]const u8 {
    if (agent.len == 0 and std.mem.indexOfScalar(u8, address, ' ') == null) return address;
    return std.fmt.allocPrint(gpa, " {d} {s}{s}", .{ address.len, address, agent });
}

/// A member of a JSON object that is itself an object, or null.
fn member(value: std.json.Value, name: []const u8) ?std.json.ObjectMap {
    if (value != .object) {
        return null;
    }
    const found = value.object.get(name) orelse return null;
    return if (found == .object) found.object else null;
}

/// A per-entry failure inside a successful batch: the status the single lookup
/// would have answered, and its message, with no headers at all - so a 429 here
/// is a spent quota, which is the only kind the API puts in an entry.
fn entryFailure(value: std.json.Value) Batch.Failure {
    var failure: Batch.Failure = .{ .err = error.ServerError };
    failure.diagnostics.status = 200;
    if (value != .object) {
        failure.diagnostics.setMessage("the entry was not an object");
        return failure;
    }
    var status: u16 = 500;
    if (value.object.get("status")) |given| {
        if (given == .integer) {
            status = std.math.cast(u16, given.integer) orelse 500;
        }
    }
    failure.err = errors.classify(status, false);
    failure.diagnostics.status = status;
    if (value.object.get("error")) |message| {
        if (message == .string) {
            failure.diagnostics.setMessage(message.string);
        }
    }
    return failure;
}

test "a client builds with no key, an empty one, or a blank one" {
    const gpa = std.testing.allocator;
    var threaded: Io.Threaded = .init(gpa, .{});
    defer threaded.deinit();

    for ([_]?[]const u8{ null, "", "  " }) |api_key| {
        var client = try Client.init(gpa, threaded.io(), .{ .api_key = api_key });
        defer client.deinit();
        try std.testing.expect(client.transport.authorization == null);
    }
}

test "oauth goes to the apex of the default host" {
    const gpa = std.testing.allocator;
    var threaded: Io.Threaded = .init(gpa, .{});
    defer threaded.deinit();

    var client = try Client.init(gpa, threaded.io(), .{});
    defer client.deinit();
    try std.testing.expectEqualStrings("https://api.internetdata.io", client.transport.base_url.slice());
    try std.testing.expectEqualStrings("https://internetdata.io", client.transport.oauth_base_url.slice());
}
