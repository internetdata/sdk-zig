const std = @import("std");

const strict = @import("strict.zig");

const Allocator = std.mem.Allocator;

/// What the API answers for one address, exactly as the spec describes it.
///
/// **An optional member is one your plan does not include.** It never means "we
/// could not check", so `null` and `false` are genuinely different answers:
/// `null` is "not in your plan", `false` is "checked, and no". This is the
/// single most important semantic in the library, and it is why every
/// tier-gated flag is a `?bool` rather than a `bool`, and every paid member of a
/// shared object (`location.city`, `asn.type`, `company.type`) and every paid
/// object (`company`, `abuse`) an optional too: an answer that leaves one out
/// (the basics) reads it null, never `false`, `""` or an empty object.
/// `orelse` is the reader for callers who only want to know whether an address
/// is flagged:
///
/// ```
/// if (result.value.is_hosting orelse false) { ... }
/// ```
///
/// A detail object that is present but empty (every field null) means the flag
/// above it is false, and so does an empty `web`. A populated one always
/// carries every one of its keys, empty values included.
///
/// An answer whose `cap_reached` is true (none is today) is never handed back as
/// one: a lookup that reads it raises `error.QuotaExceeded` and gives it as
/// `Diagnostics.result`, so it is never read as a full answer by accident.
///
/// Mirrors `components.schemas.LookupResponse` in spec/openapi.yaml. Field names
/// are the wire names, so `std.json` matches them without a rename table, and a
/// spec change is picked up by editing this struct.
pub const Answer = struct {
    /// The address looked up: `::ffff:a.b.c.d` answers as `a.b.c.d`, and any
    /// other IPv6 address in its canonical text (RFC 5952). A bogon answered
    /// locally keeps the text you passed.
    ip: []const u8,
    /// Reserved space, answered from the address alone. The client answers a
    /// bogon itself, and never sends one.
    is_bogon: bool,
    is_vpn: ?bool = null,
    is_tor: bool,
    is_relay: bool,
    is_resproxy: ?bool = null,
    is_dcproxy: ?bool = null,
    is_mobproxy: ?bool = null,
    /// ISP Proxy IP: a proxy server in a datacenter, on address space an
    /// internet service provider registers or announces. On a paid plan.
    is_ispproxy: ?bool = null,
    is_pubproxy: ?bool = null,
    is_hosting: ?bool = null,
    is_cdn: ?bool = null,
    /// Bot IP: an automated client's address, such as a search engine's or an AI
    /// company's crawler, an uptime monitor, an internet scanner or a webhook
    /// sender. `bot` says whose. On a paid plan;
    /// null when the answer leaves it out (the basics), as for the seven flags
    /// below it.
    is_bot: ?bool = null,
    is_anycast: bool,
    /// Carrier IP: a mobile carrier's address space. On a paid plan.
    is_carrier: ?bool = null,
    /// Satellite IP: a satellite operator's address space. On a paid plan.
    is_satellite: ?bool = null,
    /// SSH IP: an SSH server answered here. On a paid plan.
    is_ssh: ?bool = null,
    /// SMTP IP: a mail server answered here. On a paid plan.
    is_smtp: ?bool = null,
    /// Web IP: a web server answered here on port 80 or 443. On a paid plan.
    is_web: ?bool = null,
    /// DNS Resolver IP: an open DNS resolver answered here. On a paid plan.
    is_dns_resolver: ?bool = null,
    /// BitTorrent IP: a BitTorrent client was seen here in the last 90 days. On a paid plan.
    is_bittorrent: ?bool = null,
    /// IP Place: the address's range serves a place, such as an airport, a hotel or
    /// a campus. On a paid plan.
    is_place: ?bool = null,
    vpn: ?ClassDetail = null,
    tor: ClassDetail,
    relay: ClassDetail,
    resproxy: ?ProxyDetail = null,
    dcproxy: ?ProxyDetail = null,
    mobproxy: ?ProxyDetail = null,
    /// ISP Proxy IP's row; empty when `is_ispproxy` is false. On a paid plan.
    ispproxy: ?IspproxyDetail = null,
    pubproxy: ?PubproxyDetail = null,
    hosting: ?ClassDetail = null,
    cdn: ?ClassDetail = null,
    /// Whose bot uses the address, on a paid plan;
    /// empty when `is_bot` is false.
    bot: ?BotDetail = null,
    carrier: ?CarrierDetail = null,
    satellite: ?SatelliteDetail = null,
    ssh: ?SshDetail = null,
    smtp: ?SmtpDetail = null,
    /// A row per port that answered, lowest first; empty when `is_web` is false.
    web: ?[]const WebDetail = null,
    dns_resolver: ?DnsResolverDetail = null,
    bittorrent: ?BitTorrentDetail = null,
    /// IP Place's row; empty when `is_place` is false. On a paid plan that includes it.
    place: ?PlaceDetail = null,
    location: Location,
    asn: Asn,
    /// Who uses the address, on a paid plan; null
    /// when the answer leaves it out (the basics).
    company: ?Company = null,
    /// The name the address's reverse DNS (PTR) record points to, empty when it
    /// has none.
    hostname: []const u8,
    /// Where to report abuse from the address, on a paid plan; null when the
    /// answer leaves it out (the basics).
    abuse: ?AbuseContact = null,
    whois: ?Whois = null,
    rwhois: ?Rwhois = null,
    /// How many registered domains resolve to the address, and the 10 most
    /// popular; on a paid plan.
    reverse_ip: ?ReverseIp = null,
    /// Deprecated: use reverse_ip, which is the same object. Served beside it
    /// until the next major version.
    hosted_domains: ?HostedDomains = null,
    /// The agent the `user_agent` sent with the lookup names, and whether the
    /// address bears it out; on a paid plan that includes it, and only when one was
    /// sent. A bogon is answered locally and never carries one.
    user_agent: ?UserAgentVerdict = null,
    /// Deprecated: no longer returned, so it reads null. A key past its
    /// organization's quota, or a paid key's overage cap, is refused with a 429
    /// rather than answered. A lookup that reads a true one still raises
    /// `error.QuotaExceeded`, and the member stays until the next major version.
    cap_reached: ?bool = null,
};

/// Dates arrive as `YYYY-MM-DD` strings, or empty, and stay strings: Zig has no
/// date type in its standard library, and inventing one here would decide the
/// calendar question for every consumer.
///
/// The detail shape for VPN IP, Tor IP, Relay IP, Hosting IP and CDN IP.
pub const ClassDetail = struct {
    /// The provider's ID in its catalog; empty for an unattributed range, and on
    /// Tor.
    provider: ?[]const u8 = null,
    provider_name: ?[]const u8 = null,
    /// `high`, `medium` or `low`.
    confidence: ?[]const u8 = null,
    last_seen: ?[]const u8 = null,
};

/// The residential, datacenter and mobile proxy families, measured over a
/// rolling 90 day window.
pub const ProxyDetail = struct {
    provider: ?[]const u8 = null,
    provider_name: ?[]const u8 = null,
    first_seen: ?[]const u8 = null,
    last_seen: ?[]const u8 = null,
    hits: ?i64 = null,
    hits_days_pct: ?i64 = null,
    providers_num: ?i64 = null,
    /// How the address matched: `address` (this address itself) or `block`
    /// (another address in its IPv6 /64), on the residential and mobile proxy
    /// details only. A string, so a value added later does not fail the answer.
    match: ?[]const u8 = null,
};

/// ISP Proxy IP: a proxy server in a datacenter, on address space an internet
/// service provider registers or announces, listed at least once in the last 90
/// days. It has no hit counts: those belong to `ProxyDetail`. Dates are
/// `YYYY-MM-DD`.
pub const IspproxyDetail = struct {
    /// The proxy network's ID in its catalog, empty where unattributed, and
    /// the likely one below `high` confidence.
    provider: ?[]const u8 = null,
    /// The name the catalog gives it.
    provider_name: ?[]const u8 = null,
    /// The first day the address was listed as an ISP proxy, kept while it stays
    /// listed.
    first_seen: ?[]const u8 = null,
    /// The last day it was listed, earlier than the newest day once it is no
    /// longer listed.
    last_seen: ?[]const u8 = null,
    /// How sure we are that the address is an ISP proxy: `high` where we're
    /// sure, `medium` where it likely is, and `low` where it may be, on
    /// evidence too weak to block it on alone. A string, so a value added later
    /// does not fail the answer.
    confidence: ?[]const u8 = null,
};

/// The address in Public Proxy IP: whether a public proxy listens on it
/// (`entry`), whether one's traffic leaves from it (`exit`), and their
/// protocols, empty where only the address is known.
pub const PubproxyDetail = struct {
    entry: ?bool = null,
    exit: ?bool = null,
    protocols: ?[]const []const u8 = null,
    num_ports: ?i64 = null,
    num_proxies: ?i64 = null,
    last_seen: ?[]const u8 = null,
    last_usable: ?[]const u8 = null,
};

/// The bot operator whose bot uses the address, and what its bots do. Dates
/// are `YYYY-MM-DD`.
pub const BotDetail = struct {
    /// The bot operator's ID in Bot Provider; for an address that is not
    /// verified, the operator its claim named. Empty where no operator is known.
    provider: ?[]const u8 = null,
    /// The operator's name, the one its claim named for an address that is not
    /// verified; empty where no operator is known.
    provider_name: ?[]const u8 = null,
    /// The bots the address serves, as their user agents name them
    /// (`Googlebot`, `GPTBot`); for an address that is not verified, the bots
    /// it claimed to be. Empty when none is named.
    agents: ?[]const []const u8 = null,
    /// What those bots do, e.g. `search_engine` or `ai_training`; empty where
    /// unknown.
    categories: ?[]const []const u8 = null,
    /// Whether the operator vouches for the address, so the bots in `agents`
    /// really are its.
    verified: ?bool = null,
    /// `verified`, `declared`, `spoofed` or `undeclared`.
    identity: ?[]const u8 = null,
    /// `list`, `rdns` or `owner` for a verified address; empty otherwise.
    verified_by: ?[]const u8 = null,
    /// `high`, `medium` or `low`.
    confidence: ?[]const u8 = null,
    first_seen: ?[]const u8 = null,
    last_seen: ?[]const u8 = null,
};

/// The agent a `User-Agent` names, and whether the address bears it out.
pub const UserAgentVerdict = struct {
    /// The agent named, such as `Googlebot` or `Chrome`; `Unknown` where it
    /// names none.
    agent: []const u8,
    /// `browser`, `inapp`, `automation`, `bot`, `ai-bot`, `http-client` or
    /// `unknown`.
    kind: []const u8,
    /// `verified`, `spoofed`, `unverifiable` or `not_bot`, kept a string so a
    /// value added later does not fail the answer.
    verdict: []const u8,
};

/// The mobile carrier whose address space holds the address.
pub const CarrierDetail = struct {
    name: ?[]const u8 = null,
    mcc: ?[]const u8 = null,
    mnc: ?[]const u8 = null,
    country: ?[]const u8 = null,
    confidence: ?[]const u8 = null,
};

/// The satellite operator whose address space holds the address.
pub const SatelliteDetail = struct {
    provider: ?[]const u8 = null,
    provider_name: ?[]const u8 = null,
    orbit: ?[]const u8 = null,
    segment: ?[]const u8 = null,
    country: ?[]const u8 = null,
    asn: ?i64 = null,
    confidence: ?[]const u8 = null,
};

/// The SSH server that answered at the address.
pub const SshDetail = struct {
    port: ?i64 = null,
    banner: ?[]const u8 = null,
    host_key_fp: ?[]const u8 = null,
    session_ok: ?bool = null,
    first_seen: ?[]const u8 = null,
    last_seen: ?[]const u8 = null,
};

/// The mail server that answered at the address.
pub const SmtpDetail = struct {
    port: ?i64 = null,
    banner: ?[]const u8 = null,
    session_ok: ?bool = null,
    first_seen: ?[]const u8 = null,
    last_seen: ?[]const u8 = null,
};

/// One port a web server answered on. A row is only ever served whole.
pub const WebDetail = struct {
    port: i64,
    tls_ok: bool,
    session_ok: bool,
    status_code: i64,
    server: []const u8,
    /// Where the answer redirected, if it did.
    location: []const u8,
    title: []const u8,
    cert_subject_cn: []const u8,
    cert_subject_o: []const u8,
    cert_issuer_dn: []const u8,
    cert_browser_trusted: bool,
    tls_version: []const u8,
    first_seen: []const u8,
    last_seen: []const u8,
};

/// The open DNS resolver that answered at the address.
pub const DnsResolverDetail = struct {
    port: ?i64 = null,
    recursion_available: ?bool = null,
    rcode: ?i64 = null,
    answer_correct: ?bool = null,
    first_seen: ?[]const u8 = null,
    last_seen: ?[]const u8 = null,
};

/// The BitTorrent client seen at the address in the last 90 days.
pub const BitTorrentDetail = struct {
    verified: ?bool = null,
    id_matches_ip: ?bool = null,
    first_seen: ?[]const u8 = null,
    last_seen: ?[]const u8 = null,
    last_reachable: ?[]const u8 = null,
    days_seen: ?i64 = null,
    num_ports: ?i64 = null,
    peak_num_ports: ?i64 = null,
    indexer: ?bool = null,
    /// The two-letter codes its clients name themselves by.
    clients: ?[]const []const u8 = null,
};

/// IP Place: the place the address's range serves.
pub const PlaceDetail = struct {
    /// The kind of place, such as `airport`, `hotel`, `stadium` or `university`; the
    /// categories grow over time.
    category: ?[]const u8 = null,
    /// The place's name, empty where it is not known or the place moves.
    name: ?[]const u8 = null,
    /// The brand or chain the place belongs to, empty where none is known.
    brand: ?[]const u8 = null,
    /// The place's latitude and longitude, as exact as `coord_precision` says:
    /// null for a place that moves, and where the plan does not include them.
    /// Null is no point, never 0.
    latitude: ?f64 = null,
    longitude: ?f64 = null,
    /// The place's city, or the range's where the place's is not known; empty for
    /// a place that moves.
    city: ?[]const u8 = null,
    /// ISO 3166 country code of the place, or of the range where the place's is not known.
    country: ?[]const u8 = null,
    /// An airport's three-letter IATA code, empty for any other place.
    iata: ?[]const u8 = null,
    /// `high` or `medium`: how sure we are that the range serves the place,
    /// `medium` less sure than `high`. A string, so a value added later does not
    /// fail the answer.
    confidence: ?[]const u8 = null,
    /// The region (state or province) that city is in, empty where it has none or
    /// the place moves.
    region: ?[]const u8 = null,
    /// What `latitude` and `longitude` point at: `place`, the place itself;
    /// `address`, its street address; `postal_code` or `city`, the center of
    /// either. Empty for a place that moves, and null where the plan does not
    /// include the point. A string, so a value added later does not fail the
    /// answer.
    coord_precision: ?[]const u8 = null,
};

/// Where the address is. The country members are on every plan, an empty string
/// where they are not known; the rest are paid members, null when your plan does
/// not include them.
pub const Location = struct {
    /// The continent code, e.g. `EU`.
    continent: []const u8,
    continent_name: []const u8,
    /// The ISO 3166-1 alpha-2 country code, e.g. `AT`.
    country: []const u8,
    country_name: []const u8,
    /// The IANA time zone, e.g. `Europe/Vienna`.
    timezone: []const u8,
    /// The ISO 4217 code of the country's currency, e.g. `EUR`.
    currency_code: []const u8,
    currency_name: []const u8,
    currency_symbol: []const u8,
    flag_emoji: []const u8,
    /// The flag's code points, e.g. `U+1F1E6 U+1F1F9`.
    flag_unicode: []const u8,
    region: ?[]const u8 = null,
    /// The ISO 3166-2 region code.
    region_code: ?[]const u8 = null,
    city: ?[]const u8 = null,
    postal_code: ?[]const u8 = null,
    latitude: ?f64 = null,
    longitude: ?f64 = null,
    /// The radius in km holding the true location with 67% confidence.
    accuracy_radius: ?i64 = null,
    geoname_id: ?[]const u8 = null,
    /// The US TV market (DMA) code.
    dma_code: ?[]const u8 = null,
    last_changed: ?[]const u8 = null,

    /// Every member present and empty, as the API answers a bogon on a paid
    /// plan.
    pub const empty: Location = .{
        .continent = "",
        .continent_name = "",
        .country = "",
        .country_name = "",
        .timezone = "",
        .currency_code = "",
        .currency_name = "",
        .currency_symbol = "",
        .flag_emoji = "",
        .flag_unicode = "",
        .region = "",
        .region_code = "",
        .city = "",
        .postal_code = "",
        .latitude = 0,
        .longitude = 0,
        .accuracy_radius = 0,
        .geoname_id = "",
        .dma_code = "",
        .last_changed = "",
    };
};

/// The autonomous system announcing the address. `asn` is 0 and the rest empty
/// where no announcement covers it.
pub const Asn = struct {
    /// The AS number, or 0.
    asn: i64,
    /// The organization that operates the AS.
    name: []const u8,
    /// The AS operator's own domain.
    domain: []const u8,
    /// The kind of network it runs, e.g. `isp` or `hosting`. On a paid plan;
    /// null when the answer leaves it out.
    type: ?[]const u8 = null,
    /// The announced prefix covering the address.
    prefix: []const u8,
    /// The country its registry assigned it to.
    country: ?[]const u8 = null,
    /// The announcement's RPKI status.
    rpki_status: ?[]const u8 = null,

    /// AS 0 and every other member present and empty, as the API answers a
    /// bogon on a paid plan.
    pub const empty: Asn = .{
        .asn = 0,
        .name = "",
        .domain = "",
        .type = "",
        .prefix = "",
        .country = "",
        .rpki_status = "",
    };
};

/// Who uses the address.
pub const Company = struct {
    name: []const u8,
    domain: []const u8,
    /// `hosting`, `isp`, `business`, `education` or `government`.
    type: ?[]const u8 = null,
    /// The ISO 3166 country code.
    country: ?[]const u8 = null,

    pub const empty: Company = .{ .name = "", .domain = "", .type = "", .country = "" };
};

/// Where to report abuse from the address.
pub const AbuseContact = struct {
    email: []const u8,
    name: ?[]const u8 = null,
    phone: ?[]const u8 = null,
    address: ?[]const u8 = null,
    country: ?[]const u8 = null,
    /// The registry block the contact was derived from.
    network: ?[]const u8 = null,
    /// Whether ARIN reports the contact answered its yearly validation.
    validated: ?bool = null,
    unvalidated_since: ?[]const u8 = null,

    pub const empty: AbuseContact = .{
        .email = "",
        .name = "",
        .phone = "",
        .address = "",
        .country = "",
        .network = "",
        .validated = false,
        .unvalidated_since = "",
    };
};

/// The most specific registry record covering the address.
pub const Whois = struct {
    /// The record's network name.
    id: []const u8,
    name: []const u8,
    /// The registry's handle for the holder.
    org: []const u8,
    country: []const u8,
    status: []const u8,
    /// The registry, or `rwhois`.
    source: []const u8,
    domain: []const u8,
    abuse_email: []const u8,
    /// The AS announcing the record's start address.
    asn: i64,

    pub const empty: Whois = .{
        .id = "",
        .name = "",
        .org = "",
        .country = "",
        .status = "",
        .source = "",
        .domain = "",
        .abuse_email = "",
        .asn = 0,
    };
};

/// The network as the operator's own RWHOIS server publishes it.
pub const Rwhois = struct {
    id: []const u8,
    name: []const u8,
    country: []const u8,
    /// The operator that published it.
    source: []const u8,
    domain: []const u8,
    abuse_email: []const u8,

    pub const empty: Rwhois = .{
        .id = "",
        .name = "",
        .country = "",
        .source = "",
        .domain = "",
        .abuse_email = "",
    };
};

/// From Reverse IP: how many registered domains resolve to the address, and
/// the 10 most popular.
pub const ReverseIp = struct {
    /// How many registered domains resolve to the address.
    total: i64,
    /// Up to 10 of them, the most popular first; empty when none does.
    domains: ?[]const []const u8 = null,
};

/// Deprecated: use `ReverseIp`, the same shape.
pub const HostedDomains = struct {
    /// How many registered domains resolve to the address.
    total: i64,
    /// Up to 10 of them, the most popular first; empty when none does.
    domains: ?[]const []const u8 = null,
};

/// What the API answers for one autonomous system. Absent is "not in your
/// plan" here as in `Answer`.
///
/// Mirrors `components.schemas.AsnLookupResponse` in spec/openapi.yaml.
pub const AsnAnswer = struct {
    asn: i64,
    /// Its operator.
    name: []const u8,
    /// The country its registry assigned it to.
    country: []const u8,
    /// The registry that allocated it.
    registry: []const u8,
    /// When, as `YYYY-MM-DD`.
    allocated: []const u8,
    /// Its operator's domain.
    domain: []const u8,
    type: ?[]const u8 = null,
    /// IPv4 addresses it announces.
    num_ips: ?i64 = null,
    num_prefixes4: ?i64 = null,
    num_prefixes6: ?i64 = null,
    rpki_valid: ?i64 = null,
    rpki_invalid: ?i64 = null,
    rpki_not_found: ?i64 = null,
    /// Its ASN Whois record, every column, empty where the registry states
    /// nothing.
    whois: ?std.json.ArrayHashMap([]const u8) = null,
    /// What it announces, IPv4 then IPv6, up to 20000 a family.
    prefixes: ?[]const AsnPrefix = null,
    /// Its rank in ASN Extended by customer cone, 1 the largest; 0 for an AS
    /// seen in no AS path.
    rank: ?i64 = null,
    /// Whether it is one of the transit-free networks at the top of the
    /// hierarchy.
    tier1: ?bool = null,
    /// How many AS numbers it gets transit from.
    num_upstreams: ?i64 = null,
    /// Those AS numbers, ascending, up to 20000.
    upstreams: ?[]const i64 = null,
    /// How many AS numbers it exchanges its own and its customers' routes with.
    num_peers: ?i64 = null,
    /// Those AS numbers, ascending, up to 20000.
    peers: ?[]const i64 = null,
    /// How many AS numbers it provides transit to.
    num_downstreams: ?i64 = null,
    /// Those AS numbers, ascending, up to 20000.
    downstreams: ?[]const i64 = null,
    /// How many registered domains it hosts, and the 10 most popular.
    reverse_asn: ?ReverseAsn = null,
    /// Deprecated: use reverse_asn, which is the same object. Served beside it
    /// until the next major version.
    hosted_domains: ?AsnHostedDomains = null,
    /// As on `Answer`.
    cap_reached: ?bool = null,
};

/// From Reverse ASN: how many registered domains the AS hosts, and the 10 most
/// popular.
pub const ReverseAsn = struct {
    /// How many registered domains resolve to an address the AS announces.
    total: i64,
    /// Up to 10 of them, the most popular first; empty when none does.
    domains: ?[]const []const u8 = null,
};

/// Deprecated: use `ReverseAsn`, the same shape.
pub const AsnHostedDomains = struct {
    /// How many registered domains resolve to an address the AS announces.
    total: i64,
    /// Up to 10 of them, the most popular first; empty when none does.
    domains: ?[]const []const u8 = null,
};

pub const AsnPrefix = struct {
    prefix: []const u8,
    /// How many peers saw it.
    peer_count: i64,
    rpki_status: []const u8,
    first_seen: []const u8,
    /// Where its first address is.
    country: []const u8,
    /// IPv4 addresses it covers; 0 for IPv6.
    size: i64,
    /// Every other AS announcing it.
    other_origins: []const i64,
};

/// What the API answers for one domain. Absent is "not in your plan" here as in
/// `Answer`.
///
/// Mirrors `components.schemas.DomainLookupResponse` in spec/openapi.yaml.
pub const DomainAnswer = struct {
    /// The domain, lowercase and in punycode.
    domain: []const u8,
    is_registered: bool,
    is_disposable: ?bool = null,
    has_a: bool,
    has_aaaa: bool,
    has_mx: bool,
    has_ns: bool,
    has_cname: bool,
    /// The records themselves, up to 100 a type.
    dns: ?DomainDns = null,
    /// The network announcing each address in `dns.a` and then `dns.aaaa`;
    /// empty where it resolves to none.
    hosting: ?[]const DomainHost = null,
    /// The other registered domains on its first IPv4 address.
    reverse_ip: ?DomainReverseIp = null,
    /// Deprecated: use reverse_ip, which is the same object. Served beside it
    /// until the next major version.
    cohosted_domains: ?CohostedDomains = null,
    /// The registered domains using it as their nameserver.
    reverse_ns: ?DomainReverseNs = null,
    /// The registered domains using it as their mail server.
    reverse_mx: ?DomainReverseMx = null,
    /// The company IP Company names by the domain, else by its registrable
    /// domain; every member empty when it names none.
    company: ?DomainCompany = null,
    /// The organization's IP ranges.
    ip_ranges: ?DomainIpRanges = null,
    /// Empty when `is_disposable` is false.
    disposable: ?DisposableDetail = null,
    /// What our crawl last read of its own home page.
    web: ?DomainWeb = null,
    /// The registered domains whose home page redirects to it.
    redirects: ?DomainRedirects = null,
    /// The registered domains whose home page links to it.
    backlinks: ?DomainBacklinks = null,
    /// As on `Answer`.
    cap_reached: ?bool = null,
};

pub const DomainDns = struct {
    a: []const DnsAddressRecord,
    aaaa: []const DnsAddressRecord,
    mx: []const DnsMxRecord,
    ns: []const DnsNsRecord,
    cname: []const DnsCnameRecord,
};

pub const DnsAddressRecord = struct {
    ip: []const u8,
    last_seen: []const u8,
};

pub const DnsMxRecord = struct {
    priority: i64,
    host: []const u8,
    last_seen: []const u8,
};

pub const DnsNsRecord = struct {
    host: []const u8,
    last_seen: []const u8,
};

pub const DnsCnameRecord = struct {
    target: []const u8,
    last_seen: []const u8,
};

/// An address the domain resolves to and the network announcing it.
pub const DomainHost = struct {
    ip: []const u8,
    /// As an address lookup's `asn`, every member empty where none is known.
    asn: Asn,
};

/// From Reverse IP: the other registered domains on the domain's first IPv4
/// address, how many and the 10 most popular.
pub const DomainReverseIp = struct {
    /// The domain's first IPv4 address, empty where it has none.
    ip: []const u8,
    /// How many other registered domains resolve to it.
    total: i64,
    /// Up to 10 of them, the most popular first, the domain itself left out.
    domains: []const []const u8,
};

/// From Reverse NS: the registered domains using the domain as their
/// nameserver, how many and the 10 most popular.
pub const DomainReverseNs = struct {
    /// How many other registered domains name this one in their own NS records.
    total: i64,
    /// Up to 10 of them, the most popular first, the domain itself left out.
    domains: []const []const u8,
};

/// From Reverse MX: the registered domains using the domain as their mail
/// server, how many and the 10 most popular.
pub const DomainReverseMx = struct {
    /// How many other registered domains name this one in their own MX records.
    total: i64,
    /// Up to 10 of them, the most popular first, the domain itself left out.
    domains: []const []const u8,
};

/// The company IP Company names by the domain, else by its registrable domain:
/// the same company an address lookup shows for its addresses. Every member is
/// empty when none is named.
pub const DomainCompany = struct {
    /// The company, by the name most of its addresses carry in IP Company.
    name: []const u8,
    /// Its domain, the registrable one when the domain looked up is a subdomain
    /// of it.
    domain: []const u8,
    /// What kind of organization: hosting, isp, business, education, government.
    type: []const u8,
    /// ISO 3166 country code, the one most of its addresses carry.
    country: []const u8,
};

/// Deprecated: use `DomainReverseIp`, the same shape.
pub const CohostedDomains = struct {
    /// The domain's first IPv4 address, empty where it has none.
    ip: []const u8,
    /// How many other registered domains resolve to it.
    total: i64,
    /// Up to 10 of them, the most popular first, the domain itself left out.
    domains: []const []const u8,
};

/// What our crawl last read of the domain's own home page, every member empty
/// where it holds none.
pub const DomainWeb = struct {
    /// The URL of the home page read.
    url: []const u8,
    /// An English page's title.
    title: []const u8,
    /// An English page's description.
    description: []const u8,
    /// The day it was last read, empty when the crawl holds no page.
    last_seen: []const u8,
    links: DomainWebLinks,
};

/// The external hosts the home page links to.
pub const DomainWebLinks = struct {
    /// How many.
    total: i64,
    /// Up to 10 of them.
    hosts: []const []const u8,
};

/// The registered domains whose home page redirects to the domain.
pub const DomainRedirects = struct {
    /// How many.
    total: i64,
    /// Up to 10 of them, the most popular first.
    domains: []const []const u8,
};

/// The registered domains whose home page links to the domain.
pub const DomainBacklinks = struct {
    /// How many.
    total: i64,
    /// Up to 10 of them, the most popular first.
    domains: []const []const u8,
};

pub const DomainIpRanges = struct {
    /// The organization's domain, its main one where it has several.
    domain: []const u8,
    /// Where its home page redirects, when that is how it was reached.
    redirects_to: []const u8,
    /// How many ranges it holds, across every domain in `domains`.
    total: i64,
    /// IPv4 addresses across them.
    ipv4: i64,
    /// The first 1000, IPv4 before IPv6, the largest first.
    ranges: []const DomainIpRange,
    /// Each of the organization's domains its ranges are listed under, with
    /// its own counts; null where the answer does not serve them.
    domains: ?[]const DomainIpRangesDomain = null,
};

/// One of the organization's domains, with the ranges listed under it.
pub const DomainIpRangesDomain = struct {
    /// The domain.
    domain: []const u8,
    /// How many ranges are listed under it.
    total: i64,
    /// IPv4 addresses across them.
    ipv4: i64,
};

pub const DomainIpRange = struct {
    range: []const u8,
    /// Its registry name.
    name: []const u8,
    country: []const u8,
    /// The organization's domain the range is listed under; null where the
    /// answer does not serve it.
    domain: ?[]const u8 = null,
};

/// The domain in Disposable Domain.
pub const DisposableDetail = struct {
    confidence: ?[]const u8 = null,
    providers: ?[]const []const u8 = null,
    first_seen: ?[]const u8 = null,
    last_seen: ?[]const u8 = null,
};

/// One answer for an address.
pub const Lookup = Served(Answer);
/// One answer for an autonomous system.
pub const AsnLookup = Served(AsnAnswer);
/// One answer for a domain.
pub const DomainLookup = Served(DomainAnswer);

/// One answer, and the memory behind it.
///
/// Every slice reachable from `value` and `raw` lives in this arena, so
/// `deinit` is the whole cleanup. The caller owns what a lookup returns.
pub fn Served(comptime T: type) type {
    return struct {
        /// The answer, with the wire's own optionality intact.
        value: T,
        /// The untouched response body, for a field this library does not model
        /// yet. Empty for a bogon, which was computed rather than served.
        raw: []const u8,
        arena: *std.heap.ArenaAllocator,

        /// Frees the answer and everything behind it. Reads nothing of `self`
        /// once the arena is freed, since a capped answer's own copy of this
        /// struct lives inside that arena (`Diagnostics.result`).
        pub fn deinit(self: @This()) void {
            const arena = self.arena;
            const gpa = arena.child_allocator;
            arena.deinit();
            gpa.destroy(arena);
        }
    };
}

pub const ParseError = error{ OutOfMemory, Malformed };

/// A served answer, with `body` copied into the returned arena.
pub fn parseServed(comptime T: type, gpa: Allocator, body: []const u8) ParseError!Served(T) {
    var served = try empty(T, gpa);
    errdefer served.deinit();

    const arena = served.arena.allocator();
    served.raw = try arena.dupe(u8, body);
    served.value = strict.parseLeaky(T, arena, served.raw, .{
        // A field this version does not model must not fail the answer, or
        // every consumer breaks the day the API grows one.
        .ignore_unknown_fields = true,
    }) catch return error.Malformed;
    return served;
}

/// The answer a bogon gets, in the full shape the API serves at its widest plan:
/// every flag present and false, every detail object present and empty, `web`
/// empty, and location, AS, company, abuse contact and both registry records
/// with every member empty, `hostname` empty, and `reverse_ip` and its
/// deprecated twin `hosted_domains` 0 with no domains. `user_agent` and `cap_reached` describe a served
/// answer, so they stay null.
///
/// This is deliberately the WIDEST shape regardless of your plan, so a caller
/// must not infer which fields their plan includes from a bogon answer.
pub fn bogonLookup(gpa: Allocator, ip: []const u8) Allocator.Error!Lookup {
    var lookup = try empty(Answer, gpa);
    errdefer lookup.deinit();

    lookup.value = .{
        .ip = try lookup.arena.allocator().dupe(u8, ip),
        .is_bogon = true,
        .is_vpn = false,
        .is_tor = false,
        .is_relay = false,
        .is_resproxy = false,
        .is_dcproxy = false,
        .is_mobproxy = false,
        .is_ispproxy = false,
        .is_pubproxy = false,
        .is_hosting = false,
        .is_cdn = false,
        .is_bot = false,
        .is_anycast = false,
        .is_carrier = false,
        .is_satellite = false,
        .is_ssh = false,
        .is_smtp = false,
        .is_web = false,
        .is_dns_resolver = false,
        .is_bittorrent = false,
        .is_place = false,
        .vpn = .{},
        .tor = .{},
        .relay = .{},
        .resproxy = .{},
        .dcproxy = .{},
        .mobproxy = .{},
        .ispproxy = .{},
        .pubproxy = .{},
        .hosting = .{},
        .cdn = .{},
        .bot = .{},
        .carrier = .{},
        .satellite = .{},
        .ssh = .{},
        .smtp = .{},
        .web = &.{},
        .dns_resolver = .{},
        .bittorrent = .{},
        .place = .{},
        .location = .empty,
        .asn = .empty,
        .company = .empty,
        .hostname = "",
        .abuse = .empty,
        .whois = .empty,
        .rwhois = .empty,
        .reverse_ip = .{ .total = 0, .domains = &.{} },
        .hosted_domains = .{ .total = 0, .domains = &.{} },
    };
    return lookup;
}

fn empty(comptime T: type, gpa: Allocator) Allocator.Error!Served(T) {
    const arena = try gpa.create(std.heap.ArenaAllocator);
    errdefer gpa.destroy(arena);
    arena.* = .init(gpa);
    return .{ .value = undefined, .raw = "", .arena = arena };
}

/// The basics, which no plan's answer is without, and `asn.type`, which the tests
/// take out and put back.
const basics =
    \\{"ip":"1.1.1.1","is_bogon":false,"is_tor":false,"is_relay":false,"is_anycast":false,"tor":{},"relay":{},
    \\"location":{"continent":"","continent_name":"","country":"","country_name":"","timezone":"",
    \\"currency_code":"","currency_name":"","currency_symbol":"","flag_emoji":"","flag_unicode":""},
    \\"asn":{"asn":0,"name":"","domain":"","type":"","prefix":"","country":"","rpki_status":""},
    \\"hostname":""
;

fn withMember(comptime member: []const u8) []const u8 {
    return basics ++ "," ++ member ++ "}";
}

test "an absent flag is null and a served false flag is false" {
    const free_tier = try parseServed(Answer, std.testing.allocator, basics ++ "}");
    defer free_tier.deinit();
    try std.testing.expectEqualStrings("1.1.1.1", free_tier.value.ip);
    try std.testing.expectEqual(false, free_tier.value.is_tor);
    try std.testing.expectEqual(@as(?bool, null), free_tier.value.is_hosting);
    try std.testing.expectEqual(false, free_tier.value.is_hosting orelse false);
    try std.testing.expectEqual(@as(?[]const u8, null), free_tier.value.location.city);
    try std.testing.expectEqualStrings("", free_tier.value.asn.rpki_status.?);

    const served = try parseServed(Answer, std.testing.allocator, withMember("\"is_hosting\":false"));
    defer served.deinit();
    try std.testing.expectEqual(@as(?bool, false), served.value.is_hosting);
}

test "an empty detail object is present, not absent" {
    const lookup = try parseServed(Answer, std.testing.allocator, withMember("\"vpn\":{},\"web\":[]"));
    defer lookup.deinit();
    try std.testing.expect(lookup.value.vpn != null);
    try std.testing.expectEqual(@as(?[]const u8, null), lookup.value.vpn.?.provider);
    try std.testing.expectEqual(@as(usize, 0), lookup.value.web.?.len);
    try std.testing.expect(lookup.value.hosting == null);
}

test "an unknown field does not fail the answer" {
    const lookup = try parseServed(Answer, std.testing.allocator, withMember("\"is_quantum\":true"));
    defer lookup.deinit();
    try std.testing.expectEqual(false, lookup.value.is_bogon);
}

test "a body missing a required member is malformed" {
    try std.testing.expectError(
        error.Malformed,
        parseServed(Answer, std.testing.allocator, "{\"ip\":\"1.1.1.1\",\"is_bogon\":false}"),
    );
    try std.testing.expectError(
        error.Malformed,
        parseServed(AsnAnswer, std.testing.allocator, "{\"asn\":9009,\"name\":\"n\"}"),
    );
    try std.testing.expectError(
        error.Malformed,
        parseServed(DomainAnswer, std.testing.allocator, "{\"domain\":\"example.com\"}"),
    );
}

test "a required member a struct literal may leave out is still required on the wire" {
    const gpa = std.testing.allocator;
    const cases = [_]struct { from: []const u8, to: []const u8 }{
        .{ .from = "\"prefix\":\"\",\"country\":\"\"", .to = "\"prefix\":\"\"" },
        .{ .from = "\"prefix\":\"\",\"country\":\"\"", .to = "\"prefix\":\"\",\"country\":null" },
        .{ .from = ",\"rpki_status\":\"\"", .to = "" },
        .{ .from = ",\"rpki_status\":\"\"", .to = ",\"rpki_status\":null" },
    };
    for (cases) |case| {
        const body = try std.mem.replaceOwned(u8, gpa, basics ++ "}", case.from, case.to);
        defer gpa.free(body);
        try std.testing.expect(!std.mem.eql(u8, body, basics ++ "}"));
        const read = parseServed(Answer, gpa, body) catch |err| {
            try std.testing.expectEqual(error.Malformed, err);
            continue;
        };
        read.deinit();
        std.debug.print("read without refusing: {s}\n", .{body});
        return error.TestExpectedError;
    }
}

test "is_bot and a paid answer's bot are read" {
    const free = try parseServed(Answer, std.testing.allocator, basics ++ "}");
    defer free.deinit();
    try std.testing.expectEqual(@as(?bool, null), free.value.is_bot);
    try std.testing.expect(free.value.bot == null);

    const paid = try parseServed(Answer, std.testing.allocator, withMember(
        \\"bot":{"provider":"google","provider_name":"Google","agents":["Googlebot"],"categories":["search_engine"],
        \\"verified":true,"identity":"verified","verified_by":"list","confidence":"high","first_seen":"2026-11-21",
        \\"last_seen":"2026-11-21"}
    ));
    defer paid.deinit();
    const bot = paid.value.bot.?;
    try std.testing.expectEqualStrings("google", bot.provider.?);
    try std.testing.expectEqualStrings("Googlebot", bot.agents.?[0]);
    try std.testing.expectEqualStrings("search_engine", bot.categories.?[0]);
    try std.testing.expectEqual(@as(?bool, true), bot.verified);
    try std.testing.expectEqualStrings("list", bot.verified_by.?);
}

const paid_flags = [_][]const u8{
    "is_bot",  "is_carrier", "is_satellite",    "is_ssh",
    "is_smtp", "is_web",     "is_dns_resolver", "is_bittorrent",
};

test "an answer without the eight paid flags reads them null, and one with them reads as served" {
    const gpa = std.testing.allocator;
    const without = try parseServed(Answer, gpa, basics ++ "}");
    defer without.deinit();
    inline for (paid_flags) |name| try std.testing.expectEqual(@as(?bool, null), @field(without.value, name));

    const all_true = comptime blk: {
        var members: []const u8 = "";
        for (paid_flags) |name| members = members ++ (if (members.len > 0) "," else "") ++ "\"" ++ name ++ "\":true";
        break :blk members;
    };
    const with = try parseServed(Answer, gpa, withMember(all_true));
    defer with.deinit();
    inline for (paid_flags) |name| try std.testing.expectEqual(@as(?bool, true), @field(with.value, name));

    // A served false is false, not absent.
    const all_false = comptime blk: {
        var members: []const u8 = "";
        for (paid_flags) |name| members = members ++ (if (members.len > 0) "," else "") ++ "\"" ++ name ++ "\":false";
        break :blk members;
    };
    const falsy = try parseServed(Answer, gpa, withMember(all_false));
    defer falsy.deinit();
    inline for (paid_flags) |name| try std.testing.expectEqual(@as(?bool, false), @field(falsy.value, name));

    // Each one alone, so a member read as its neighbor's is caught.
    inline for (paid_flags) |name| {
        const alone = try parseServed(Answer, gpa, withMember("\"" ++ name ++ "\":true"));
        defer alone.deinit();
        inline for (paid_flags) |other| {
            const want: ?bool = if (comptime std.mem.eql(u8, name, other)) true else null;
            try std.testing.expectEqual(want, @field(alone.value, other));
        }
    }
}

test "a paid flag present as a string, a number or null is still refused" {
    const gpa = std.testing.allocator;
    inline for (paid_flags) |name| {
        inline for ([_][]const u8{ "\"false\"", "\"true\"", "1", "0", "null", "[]", "{}" }) |bad| {
            try std.testing.expectError(
                error.Malformed,
                parseServed(Answer, gpa, withMember("\"" ++ name ++ "\":" ++ bad)),
            );
        }
    }
}

test "a null on any member of a lookup's answer is refused, at any depth, but a place's point" {
    const gpa = std.testing.allocator;
    inline for (.{
        "\"is_hosting\":null",
        "\"cap_reached\":null",
        "\"user_agent\":null",
        "\"vpn\":null",
        "\"web\":null",
        "\"vpn\":{\"provider\":null}",
        "\"pubproxy\":{\"protocols\":null}",
        "\"bot\":{\"verified\":null}",
        "\"company\":{\"name\":\"n\",\"domain\":\"d\",\"type\":null}",
        "\"place\":{\"region\":null}",
    }) |member| {
        try std.testing.expectError(error.Malformed, parseServed(Answer, gpa, withMember(member)));
    }
    const moving = try parseServed(Answer, gpa, withMember("\"place\":{\"latitude\":null,\"longitude\":null}"));
    defer moving.deinit();
    try std.testing.expect(moving.value.place.?.latitude == null);

    const as = "{\"asn\":9009,\"name\":\"\",\"country\":\"\",\"registry\":\"\",\"allocated\":\"\",\"domain\":\"\"";
    inline for (.{ "\"type\":null", "\"whois\":null", "\"rank\":null", "\"upstreams\":null", "\"cap_reached\":null" }) |member| {
        try std.testing.expectError(error.Malformed, parseServed(AsnAnswer, gpa, as ++ "," ++ member ++ "}"));
    }
    const domain = "{\"domain\":\"example.com\",\"is_registered\":true,\"has_a\":true,\"has_aaaa\":false," ++
        "\"has_mx\":false,\"has_ns\":false,\"has_cname\":false";
    inline for (.{
        "\"is_disposable\":null",
        "\"web\":null",
        "\"ip_ranges\":{\"domain\":\"\",\"redirects_to\":\"\",\"total\":1,\"ipv4\":1,\"ranges\":[],\"domains\":null}",
        "\"ip_ranges\":{\"domain\":\"\",\"redirects_to\":\"\",\"total\":1,\"ipv4\":1," ++
            "\"ranges\":[{\"range\":\"\",\"name\":\"\",\"country\":\"\",\"domain\":null}]}",
    }) |member| {
        try std.testing.expectError(error.Malformed, parseServed(DomainAnswer, gpa, domain ++ "," ++ member ++ "}"));
    }
}

test "an answer without asn.type reads it null, and a wrong type or a null is still refused" {
    const gpa = std.testing.allocator;
    const body = try std.mem.replaceOwned(u8, gpa, basics ++ "}", "\"type\":\"\",", "");
    defer gpa.free(body);
    try std.testing.expect(!std.mem.eql(u8, body, basics ++ "}"));
    const without = try parseServed(Answer, gpa, body);
    defer without.deinit();
    try std.testing.expectEqual(@as(?[]const u8, null), without.value.asn.type);

    const typed = try std.mem.replaceOwned(u8, gpa, basics ++ "}", "\"type\":\"\"", "\"type\":\"hosting\"");
    defer gpa.free(typed);
    const served = try parseServed(Answer, gpa, typed);
    defer served.deinit();
    try std.testing.expectEqualStrings("hosting", served.value.asn.type.?);

    // Served empty is empty, not absent.
    const blank = try parseServed(Answer, gpa, basics ++ "}");
    defer blank.deinit();
    try std.testing.expectEqualStrings("", blank.value.asn.type.?);

    inline for ([_][]const u8{ "1", "null", "{}", "false" }) |bad| {
        const wrong = try std.mem.replaceOwned(u8, gpa, basics ++ "}", "\"type\":\"\"", "\"type\":" ++ bad);
        defer gpa.free(wrong);
        try std.testing.expectError(error.Malformed, parseServed(Answer, gpa, wrong));
    }
}

test "an answer without company and abuse reads them null, and one with them reads as served" {
    const gpa = std.testing.allocator;
    const without = try parseServed(Answer, gpa, basics ++ "}");
    defer without.deinit();
    try std.testing.expect(without.value.company == null);
    try std.testing.expect(without.value.abuse == null);
    try std.testing.expect(std.mem.indexOf(u8, without.raw, "\"company\"") == null);
    try std.testing.expect(std.mem.indexOf(u8, without.raw, "\"abuse\"") == null);

    // Each one alone, so one read as the other's is caught.
    const company = try parseServed(Answer, gpa, withMember("\"company\":{\"name\":\"n\",\"domain\":\"d\",\"type\":\"isp\"}"));
    defer company.deinit();
    try std.testing.expectEqualStrings("n", company.value.company.?.name);
    try std.testing.expectEqualStrings("d", company.value.company.?.domain);
    try std.testing.expectEqualStrings("isp", company.value.company.?.type.?);
    try std.testing.expect(company.value.abuse == null);

    const abuse = try parseServed(Answer, gpa, withMember("\"abuse\":{\"email\":\"a@b\",\"validated\":true}"));
    defer abuse.deinit();
    try std.testing.expectEqualStrings("a@b", abuse.value.abuse.?.email);
    try std.testing.expectEqual(@as(?bool, true), abuse.value.abuse.?.validated);
    try std.testing.expect(abuse.value.company == null);
}

test "a company or an abuse contact present as null or the wrong type, or without its own members, is still refused" {
    const gpa = std.testing.allocator;
    const cases = [_][]const u8{
        "\"company\":null",
        "\"company\":\"c\"",
        "\"company\":1",
        "\"company\":[]",
        "\"company\":{}",
        "\"company\":{\"name\":\"n\"}",
        "\"company\":{\"domain\":\"d\"}",
        "\"company\":{\"name\":null,\"domain\":\"d\"}",
        "\"company\":{\"name\":1,\"domain\":\"d\"}",
        "\"abuse\":null",
        "\"abuse\":\"a\"",
        "\"abuse\":1",
        "\"abuse\":[]",
        "\"abuse\":{}",
        "\"abuse\":{\"email\":null}",
        "\"abuse\":{\"email\":5}",
        "\"abuse\":{\"name\":\"n\"}",
    };
    inline for (cases) |case| {
        try std.testing.expectError(error.Malformed, parseServed(Answer, gpa, withMember(case)));
    }
}
