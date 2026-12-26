# [<img src="https://s3.internetdata.io/internetdata-public/brand/mark.svg" alt="InternetData" height="28"/>](https://internetdata.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-zig) InternetData Zig Client Library

[![CI](https://github.com/internetdata/sdk-zig/actions/workflows/ci.yml/badge.svg)](https://github.com/internetdata/sdk-zig/actions/workflows/ci.yml)
[![license](https://img.shields.io/github/license/internetdata/sdk-zig.svg)](LICENSE)

The official Zig client library for the [InternetData](https://internetdata.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-zig) API.

It tells you what InternetData's databases say about an IP address, an AS or a domain, and downloads the licensed databases themselves as CSV.GZ or MMDB.

## Getting Started

```bash
zig fetch --save git+https://github.com/internetdata/sdk-zig#v3.5.0
```

Then add the module to whatever you are building, in `build.zig`:

```zig
const internetdata = b.dependency("internetdata", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("internetdata", internetdata.module("internetdata"));
```

Requires Zig **0.16.0**, **0.17.0** or **0.17.1**. Zig is pre-1.0 and its standard library still changes shape between releases, so no other version is supported; CI builds and tests on each, and 0.16.0 is pinned in `scripts/Dockerfile`.

## Usage

**Start with a free API key**, no card needed: create one in the [console](https://app.internetdata.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-zig) and pass it in. A free key answers the basics on its organization's quota: the Tor, relay and anycast flags, the hostname, `location` to the country and `asn` without its `type`, an AS's registry row, and a domain's registration and record-type flags. Past the quota, each lookup fails with `error.QuotaExceeded` until the quota resets. A paid plan answers more, the company and its abuse contact, the VPN and proxy flags, the city, WHOIS, the services and a domain's records among them, at the volume you need ([pricing](https://internetdata.io/pricing?utm_source=readme&utm_medium=referral&utm_campaign=sdk-zig)). `company` and `abuse` read `null` on a free key.

```zig
const std = @import("std");
const internetdata = @import("internetdata");

pub fn main(init: std.process.Init) !void {
    var client = try internetdata.Client.init(init.gpa, init.io, .{
        .api_key = init.environ_map.get("INTERNETDATA_API_KEY"),
    });
    defer client.deinit();

    const result = try client.lookup("146.70.116.130");
    defer result.deinit();

    std.debug.print("{s}\n", .{result.value.location.country}); // AT
    std.debug.print("{s}\n", .{result.value.asn.name});         // M247 Europe SRL
    std.debug.print("{s}\n", .{result.value.asn.domain});       // m247global.com
}
```

The whole program is in [example/lookup.zig](example/lookup.zig); `zig build example` builds it.

`init.io` is the `std.Io` implementation your program already runs on. Outside `main`, build your own:

```zig
var threaded: std.Io.Threaded = .init(gpa, .{});
defer threaded.deinit();

var client = try internetdata.Client.init(gpa, threaded.io(), .{ .api_key = key });
defer client.deinit();
```

### Memory

Everything the client hands back is allocated with the allocator you gave `init`, and is yours to free. A `Lookup` and a `Batch` each carry a `deinit`, the catalog calls return a `std.json.Parsed` that owns its arena, and `downloadUrl` and `downloadBytes` return slices. The test suite runs under `std.testing.allocator`, so a leak fails the build.

### A paid plan's fields

A paid plan answers more, each member on a plan that includes it: `is_vpn`, `is_hosting`, `is_cdn`, the five proxy flags, `is_bot`, `is_carrier`, `is_satellite`, `is_ssh`, `is_smtp`, `is_web`, `is_dns_resolver`, `is_bittorrent` and `is_place` as well, the detail behind each flag (`bot` names whose bot is behind `is_bot`, what it does and whether its operator vouches for the address, `place` the place behind `is_place`), the rest of `location` and `asn`, `company` and `abuse`, `whois`, `rwhois` and `reverse_ip`, and `user_agent`, when a lookup sends the user agent of the request you are deciding on (below):

```zig
const result = try client.lookup("146.70.116.130");
defer result.deinit();

std.debug.print("{}\n", .{result.value.is_vpn orelse false});    // true, on a paid plan
std.debug.print("{s}\n", .{result.value.vpn.?.provider_name.?}); // Mullvad, on a paid plan
std.debug.print("{s}\n", .{result.value.location.city.?});       // Vienna, on a paid plan
std.debug.print("{s}\n", .{result.value.company.?.name});        // who uses the address, on a paid plan that includes it
```

`is_ispproxy` and `ispproxy` are paid members too: an ISP proxy, a proxy server in a datacenter on address space an internet service provider registers or announces, so you can treat it apart from a datacenter proxy. `ispproxy` names the `provider`, the `first_seen` and `last_seen` days and a `confidence` of `high`, `medium` or `low`.

`is_place` (on a paid plan) says whether the address's range serves a place, such as an airport, a hotel or a campus, and `place` (on a paid plan that includes it) names it: its `category`, `name`, `brand`, `city`, `region`, `country`, `iata` and `confidence`, and its `latitude` and `longitude`, as exact as `coord_precision` says (`place`, `address`, `postal_code` or `city`). The point is `null` for a place that moves, never 0:

```zig
if (result.value.place) |place| {
    if (place.latitude) |latitude| {
        std.debug.print("{s}: {d}\n", .{ place.name.?, latitude }); // London Heathrow Airport: 51.472
    }
}
```

The API answers a key past its organization's quota with a `429`, which the call raises as `error.QuotaExceeded`: it lasts until the quota resets, so the library never retries it. An address using no key has a quota of its own, refused the same way. An answer whose `cap_reached` is true (none is today) is not handed back as an answer either: the call fails with `error.QuotaExceeded`, status 200, and the answer is in `diagnostics.result`. Pass a `Diagnostics` and catch it:

```zig
var diagnostics: internetdata.Diagnostics = .{};
defer diagnostics.deinit();

const result = client.lookupWith("146.70.116.130", .{ .diagnostics = &diagnostics }) catch |err| switch (err) {
    error.QuotaExceeded => {
        // The quota is spent. A capped answer (status 200) is in `result`; a
        // 429 carries none.
        if (diagnostics.result) |capped| {
            std.debug.print("{s}: {s}\n", .{ capped.address.value.ip, capped.address.value.location.country });
        }
        return;
    },
    else => return err,
};
defer result.deinit();
```

Nothing turns the raise off. A private or reserved address never raises it. `lookupAsnWith`, `lookupDomainWith` and `myIpWith` raise it the same way, with `result.asn`, `result.domain` and `result.address`. A `Diagnostics` owns the answer: `deinit` frees it, and the next call it is passed to lets go of it first.

The blanks around a key, a file's trailing newline among them, are dropped, and a key of blanks alone is read as unset. A key holding any other control character is refused: every call that would send it fails with `BadRequest` before anything leaves the client.

### The visitor's user agent

Pass the `User-Agent` header of the request you are deciding on, and on a paid plan that includes it the answer carries `user_agent`: the agent it names, what kind of client that is, and whether the address bears it out (`verified`, `spoofed`, `unverifiable` or `not_bot`):

```zig
const result = try client.lookupWith("66.249.66.1", .{ .user_agent = request_user_agent });
defer result.deinit();

if (result.value.user_agent) |ua| {
    std.debug.print("{s}: {s}\n", .{ ua.agent, ua.verdict }); // Googlebot: verified
}
```

`myIpWith` takes one too. A batch takes a map from each address, exactly as you list it, to its agent:

```zig
var agents: std.StringHashMapUnmanaged([]const u8) = .empty;
defer agents.deinit(gpa);
try agents.put(gpa, "66.249.66.1", request_user_agent);

var batch = try client.lookupBatch(&.{ "66.249.66.1", "8.8.8.8" }, .{ .user_agents = agents });
defer batch.deinit();
```

An empty agent is none. Answers are cached on the address and the agent together, so an answer with an agent is never handed to the same address's lookup without one, or with another agent. A private or reserved address is answered locally and carries no `user_agent`.

### AS and domain lookups

```zig
const network = try client.lookupAsn(9009);
defer network.deinit();
std.debug.print("{s}\n", .{network.value.name}); // M247 Europe SRL

const domain = try client.lookupDomain("example.com");
defer domain.deinit();
std.debug.print("{}\n", .{domain.value.has_mx});
```

A free key answers an AS's registry row, and a domain's registration and record-type flags; a paid plan adds more, each on a plan that includes it: an AS's Whois record, the prefixes it announces with their RPKI status, its rank, Tier 1 flag, upstreams, peers and downstreams and the domains it hosts (`reverse_asn`), and a domain's DNS records, the network announcing each of its addresses, the other domains on its first IPv4 address (`reverse_ip`), the domains that use it as their nameserver (`reverse_ns`) or their mail server (`reverse_mx`), its `company`, its organization's IP ranges (`ip_ranges`, with the domains they are listed under in `domains` where the answer groups several), whether it's a disposable email domain, what its home page says and links to, and the domains whose home page redirects or links to it. Neither is cached or batched. `lookupAsnWith` and `lookupDomainWith` take a call's own options. `lookup` takes an IP address alone, and fails anything else with `BadRequest` before sending it. `hosted_domains` on an address and an AS and `cohosted_domains` on a domain are deprecated: each is served as the same object as `reverse_ip` (an address and a domain) or `reverse_asn` (an AS) and stays until the next major release.

### Your own address

```zig
const result = try client.myIp();
defer result.deinit();

std.debug.print("{s}\n", .{result.value.ip});   // the address we saw this call come from
```

Same answer `lookup` would give for that address, and the same count against your quota. It is deliberately not cached: which address you are is the whole question, and a machine that moves between networks would otherwise be told where it used to be.

### Your plan and usage

```zig
const acct = try client.myEntitlement();
defer acct.deinit();

std.debug.print("{s}\n", .{acct.value.plan.key});        // your plan's key, one per quota
std.debug.print("{s}\n", .{acct.value.plan.name});       // your plan's name, the one to show
std.debug.print("{d}\n", .{acct.value.usage.requests});  // 580
```

Usage counts against your organization's quota, from `window_start` to `window_end`: the same number a lookup is gated on. `hard_limit` is where answers stop (on a free key, the quota); `null` means never, the normal state of a paid plan with no overage cap, which is not the same as zero.

Both are yours to free, like everything else the client hands back. `myIpWith` and `myEntitlementWith` take this call's own retry budget and a `Diagnostics`.

### Batch lookup

Look up many addresses at once. Bogons and cached answers are handled locally, and everything else goes to the batch endpoint in chunks of up to 1000 addresses, in parallel. The batch endpoint needs a paid plan:

```zig
var batch = try client.lookupBatch(&.{ "146.70.116.130", "8.8.8.8", "1.1.1.1" }, .{});
defer batch.deinit();

for (batch.keys(), batch.values()) |ip, entry| {
    switch (entry) {
        .ok => |answer| std.debug.print("{s}: {s}\n", .{ ip, answer.value.asn.name }),
        .failed => |failure| std.debug.print("{s}: {s}\n", .{ ip, failure.diagnostics.message() }),
    }
}
```

Results are keyed by address, in the order you first listed each one, so duplicates in your list collapse into a single entry and one address failing never loses the rest: it carries its error as its value, with the status the API would have given that address on its own. An address the quota did not cover is that entry's `error.QuotaExceeded`, never retried, and an entry whose answer has `cap_reached` true (none does today) is that error too, status 200, with `failure.diagnostics.result.address` holding its answer; the batch returns with every other entry answered, and the `Batch` frees what its entries hold.

How many chunks are in flight at once, and how many times a failed chunk is retried, are configurable per call:

```zig
var batch = try client.lookupBatch(many_ips, .{ .concurrency = 4, .retries = 4 });
defer batch.deinit();
```

A `concurrency` of 0 fails every address with `error.BadRequest` on a batch, and panics on `Client.init`. A batch is only as concurrent as the `std.Io` you gave the client: `std.Io.Threaded` runs the requests on its thread pool, and an implementation that cannot start a second task answers them one at a time.

### Caching

Address lookups are cached by default, so repeat lookups of the same address are free:

```zig
const first = try client.lookup("146.70.116.130");  // API request
defer first.deinit();

const second = try client.lookup("146.70.116.130"); // no API request, served from the cache
defer second.deinit();
```

You can change the default cache variables (max size, TTL) on initialization, or even disable it:

```zig
var client = try internetdata.Client.init(gpa, io, .{
    .api_key = key,
    .cache = .{ .max_entries = 50_000, .ttl = .fromSeconds(6 * 60 * 60) },
});

var uncached = try internetdata.Client.init(gpa, io, .{ .api_key = key, .cache = null });
```

An answer with `cap_reached` true (none is today) is cached for a minute at most, or for the TTL when that is shorter, so a plan change or a raised overage cap reaches you within a minute. A cached one raises `error.QuotaExceeded` again on each hit, so a busy address costs one request a minute, never one per call.

Nothing else is cached. What your organization may download depends on the key, so a listing held from one client is not an answer for another.

### Private and reserved addresses

Private, loopback, link-local, documentation and multicast addresses (and their IPv6 equivalents, including the 6to4 and Teredo ranges) are answered locally, so they cost no request and no quota. The answer is the one the API gives such an address on a paid plan, so it carries every member whatever your plan; don't read your plan off it:

```zig
const result = try client.lookup("192.168.1.1");
defer result.deinit();

result.value.is_bogon; // true
result.raw.len;        // 0, this answer was computed rather than served
```

An IPv6 address with a zone, such as `fe80::1%eth0`, is judged without it, and the answer's `ip` is the text you passed.

The check is available on the client, which is handy when your inputs are addresses anyway:

```zig
client.isBogon("10.0.0.1"); // true
client.isBogon("8.8.8.8");  // false
```

It is also callable on its own, if you want it without a client:

```zig
internetdata.isBogon("10.0.0.1"); // true
```

### Database downloads

If your key carries the `db.download` scope, the licensed databases are available through `client.database()`. Keys are default-deny, so an existing one doesn't reach them until the scope is added to it.

```zig
var client = try internetdata.Client.init(init.gpa, init.io, .{ .api_key = key });
defer client.deinit();

const catalog = try client.database().list(.{});
defer catalog.deinit();

for (catalog.value) |family| {
    std.debug.print("{s} ({s})\n", .{ family.base, family.standing });
}
```

The whole program is in [example/catalog.zig](example/catalog.zig).

### The catalog

A license covers a database *family*, and a download names one of its versions, so the ID you pass to everything else comes from `versions`:

```zig
const catalog = try client.database().list(.{});
defer catalog.deinit();

const family = catalog.value[0];
family.base;                    // bogon_ip - what a license is held against
family.standing;                // licensed, expired, or unlicensed
family.license_type;          // evaluation, standard, redistribute, or null
const id = family.versions[0].id; // bogon_ip_v1 - what you download
```

`list` is the server's answer about *your* key, and nothing else assembles it.

### Metadata

`metadata` says what is inside a database without transferring anything, so poll it to decide whether today's build is worth fetching, and read `size` to budget a transfer before starting one. One document covers every format the database is built in, which is why it takes no format:

```zig
const info = try client.database().metadata(id, .{});
defer info.deinit();

std.debug.print("{s}, {d} rows, updated {s}\n", .{ info.value.id, info.value.entries, info.value.updated });
std.debug.print("{?d} bytes as csvgz\n", .{info.value.size.map.get("csvgz")});
```

### Downloads

```zig
// Straight to a file, which is the one to reach for by default.
const written = try client.database().download(id, .csvgz, "bogon_ip_v1.csv.gz", .{});

// A time-limited link, so something else can do the transfer.
const url = try client.database().downloadUrl(id, .csvgz, .{});
defer gpa.free(url);

// The bytes, in memory.
const bytes = try client.database().downloadBytes(id, .csvgz, .{});
defer gpa.free(bytes);
```

`download` holds nothing but a single chunk in memory whatever the database weighs. It writes to a neighbouring `.part` file and renames it on completion, and a transfer that stops short of the length the origin declared is an error rather than a short file, so a path that exists is a whole database, nothing partial survives a failure, and a failed refresh cannot destroy the copy already there.

`downloadBytes` holds the **entire file** in memory. The catalog spans seven orders of magnitude, from `bogon_asn_v1` at a few hundred bytes to `resproxy_ip_14d_v1` at 5.34 GiB, and a 5.34 GiB database is 5.34 GiB of resident memory here, so reach for it at the small end. `metadata` publishes the size per format without transferring anything, which is how you find out which end you are at.

`downloadUrl` hands back the link rather than the bytes, so you choose how to move the file, hand it to a downloader, or pass it on without passing on your API key. The link is presigned and authorizes itself. It only has to be valid when a transfer starts, so one already running isn't cut off when it lapses. The client never follows that redirect for you. `download` and `downloadBytes` do follow it, and that second request carries no API key: object storage has no business holding your credential.

Each of the three downloads the build that is live unless `build` names one. A `database.updated` webhook names the build it announces and carries its `sha256`, so a receiver that downloads after the next publish asks for that build to get the file the hash is of:

```zig
_ = try client.database().download("vpn_ip_v1", .mmdb, "vpn_ip_v1.mmdb", .{ .build = build });
```

A build is kept 7 days. Past that the call fails with `error.BadRequest`, `diagnostics` carrying `BUILD_GONE`, and downloading without `build` fetches the live one.

### Verifying a download

`checksums` publishes all four digests for one published file, so you can check the bytes you received:

```zig
const digests = try client.database().checksums(id, .csvgz, .{});
defer digests.deinit();
std.debug.print("{s}\n", .{digests.value.sha256});
```

### Download history

`downloads` is your organization's recent attempts, newest first, refusals included: a denial is what answers "it stopped working", and its absence answers nothing. A null limit takes the API's own default of 50, and it is clamped to 200.

```zig
const history = try client.database().downloads(20, .{});
defer history.deinit();

for (history.value) |attempt| {
    std.debug.print("{s} {s} {s}\n", .{ attempt.created, attempt.dataset_id, attempt.outcome });
}
```

### Errors

Failures are values in `internetdata.Error`, and the detail behind one arrives in a `Diagnostics` you pass in:

```zig
var diagnostics: internetdata.Diagnostics = .{};

const result = client.lookupWith("1.1.1.1", .{ .diagnostics = &diagnostics }) catch |err| {
    std.debug.print("{s} retryable={} status={?} {s}\n", .{
        internetdata.kindName(err),
        internetdata.isRetryable(err),
        diagnostics.status,
        diagnostics.message(),
    });
    return err;
};
defer result.deinit();
```

The error set is `BadRequest`, `Unauthorized`, `Forbidden`, `RateLimited`, `QuotaExceeded`, `ServerError` and `Network`, plus `OutOfMemory` from the allocator. `diagnostics.deinit()` frees the answer a capped lookup left in `diagnostics.result`, as above. `diagnostics.message()` is the API's own explanation, and a database call's result code, so a 403 there tells you whether it was `NOT_LICENSED`, `LICENSE_EXPIRED` or `IP_NOT_ALLOWED`, a call from an address the key or its organization does not allow.

Retries and how many of them are per call as well as per client:

```zig
const catalog = try client.database().list(.{ .retries = 4 });
```

`RateLimited` and `QuotaExceeded` both arrive as HTTP 429 and are not the same thing. `RateLimited` carries `Retry-After`, and the library waits and retries it for you. `QuotaExceeded` doesn't, and the library never retries it. A 429 is a key past its organization's quota (or a paid key's overage cap), an address using no key past its own quota, or something in between, such as a proxy; an answer with `cap_reached` true (none today) raises it with status 200 and the answer in `diagnostics.result`, as above. Nothing else in the 4xx range is retried at all: a misspelled database ID is a 404, and asking for it three times gets the same answer three times.

### Timeouts

Each attempt of a call gets 30 seconds by default, from connecting to the last byte of the answer. Set your own with `timeout`, on the client or on a single call:

```zig
var client = try internetdata.Client.init(gpa, threaded.io(), .{ .api_key = key, .timeout = .fromSeconds(10) });
defer client.deinit();

const result = try client.lookupWith("1.1.1.1", .{ .timeout = .fromMilliseconds(500) });
defer result.deinit();
```

A call's own value replaces the client's, longer or shorter, and `BatchOptions`, `OauthOptions` and `DeviceAuthorizationOptions` take one too. A call that runs out of time fails with `error.Network`, which is retried like any other network failure, and each retry gets the whole timeout again. A download is only held to it until object storage starts answering, so a large database is never cut off part way, and `pollDeviceToken` holds each request to it rather than the whole wait. A timeout has to be positive and at most `std.math.maxInt(i64)` nanoseconds, about 292 years. A call given one outside that fails with `error.BadRequest` without sending anything, and `Client.init` asserts it.

The timeout needs a `std.Io` that can run a second task, such as `std.Io.Threaded`. On one that can't, a call runs without it.

### Sign in with OAuth (device flow)

A program running on the person's own machine can let them sign in with a browser and pick one of their API keys, instead of asking them to paste it:

```zig
var client = try internetdata.Client.init(gpa, threaded.io(), .{});
defer client.deinit();
const device = try client.oauth().deviceAuthorization("your-client-id", .{ .scope = "account.read apikeys.read apikeys.reveal" });
defer device.deinit();
std.debug.print("Open {s} and enter {s}\n", .{ device.value.verification_uri, device.value.user_code });

const token = try client.oauth().pollDeviceToken("your-client-id", device.value, .{});
defer token.deinit();
const apikey = token.value.apikey orelse return error.NoApiKey; // none was picked, or it cannot be shown again
var keyed = try internetdata.Client.init(gpa, threaded.io(), .{ .api_key = apikey });
defer keyed.deinit();
```

A denied sign-in fails with `error.OauthAccessDenied` and a code that ran out with `error.OauthExpiredToken`. `client.oauth().revoke("your-client-id", refresh_token, .{})` signs the machine out again. Only a client we registered, such as our CLI, can use the device flow: an app of your own signs people in with the authorization code flow below.

### Sign in with OAuth (authorization code)

An app that can take a browser redirect signs the person in there instead, with a PKCE pair made for that one sign-in:

```zig
var client = try internetdata.Client.init(gpa, threaded.io(), .{});
defer client.deinit();
const redirect_uri = "http://127.0.0.1:8765/callback";
const pkce = client.oauth().createPkce();

const url = try client.oauth().authorizationUrl("your-client-id", redirect_uri, &pkce.challenge, .{ .scope = "apikeys.use", .state = "your-state" });
defer gpa.free(url);
// Open url in the browser. Its redirect to redirect_uri carries code and state.
const token = try client.oauth().exchangeAuthorizationCode("your-client-id", code, &pkce.verifier, redirect_uri, .{});
defer token.deinit();
```

Check that `state` came back as you sent it before you exchange `code`, which works once. The client ID can also be the https URL of a client metadata document your app serves, and such an app is never handed a key, so `token.value.apikey` stays `null`.

### Register a client

An app with no client ID, and no client metadata document to use as one, registers itself, then signs in with the `client_id` it gets back as the client ID for `authorizationUrl` and `exchangeAuthorizationCode`:

```zig
var client = try internetdata.Client.init(gpa, threaded.io(), .{});
defer client.deinit();
const registration = try client.oauth().register(&.{"http://127.0.0.1:8765/callback"}, .{ .client_name = "Your App" });
defer registration.deinit();
```

Each redirect URI must be https on a public host name, or http on a loopback address, which then matches any port. Nothing is kept until a person approves the client, so an app with no client ID saved can register again.

### Absent is not false

The basics, which a free key gets, leave out `is_vpn`, `is_hosting`, `is_cdn`, the five proxy flags, `is_bot`, `is_carrier`, `is_satellite`, `is_ssh`, `is_smtp`, `is_web`, `is_dns_resolver`, `is_bittorrent` and `is_place`, the detail behind every flag but Tor's and relay's (`bot` and `place` among it), `whois`, `rwhois` and `reverse_ip` (and its deprecated twin `hosted_domains`), `company` and `abuse`, and the rest of `location` and `asn`, `asn.type` among it. Every one of them reads `null` when the answer leaves it out, never `false`, `""` or an empty object, and a member the API does serve as `false` is `false`. `cap_reached` is false on every answer: a key past its organization's quota, or a paid key's overage cap, is refused with a `429` rather than answered, and the member stays for the clients that read it; a lookup that reads a true one raises `error.QuotaExceeded` (above). `user_agent` is there only when the lookup sent one, on a paid plan that includes it. `null` means "not in your plan", not "checked, and no".

```zig
const vpn = result.value.is_vpn orelse false;    // when you only want the flag
if (result.value.is_vpn == null) { ... }         // on the basics: not in your plan
if (result.value.location.city == null) { ... }  // the same, inside an object every plan answers
if (result.value.asn.type == null) { ... }       // the same, for the kind of network
if (result.value.company == null) { ... }        // company and abuse are left out whole
const ssh = result.value.is_ssh orelse false;    // null on the basics, which leave it out
```

## Other Libraries

There are official InternetData client libraries available for many languages including PHP, Python, Go, Java, and Ruby. See our GitHub at https://github.com/internetdata for more.

## About InternetData

Geolocation, anonymity, ownership, network, service and domain data for any IP address, AS or domain, by API or as databases you download.

[<picture><source media="(prefers-color-scheme: dark)" srcset="https://s3.internetdata.io/internetdata-public/brand/logo-dark.svg"><img src="https://s3.internetdata.io/internetdata-public/brand/logo.svg" alt="InternetData" height="40"/></picture>](https://internetdata.io/?utm_source=readme&utm_medium=referral&utm_campaign=sdk-zig)

## License

This project is licensed under the [MIT License](LICENSE).
