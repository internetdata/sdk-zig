# Changelog

What each release changed for you, newest first. Each line is a commit's summary, linked to its full description and diff. Releases before 2.3.0 are described by their release commits.

## 3.6.2 - 2026-12-30

### Fixes

- Take an upper-case HTTPS:// in a base URL or a download link ([`bbb5594`](https://github.com/internetdata/sdk-zig/commit/bbb559464702db7ff69bfad8b8699d418d199813))
- Refuse a base URL with any bare @ past its host ([`45bf973`](https://github.com/internetdata/sdk-zig/commit/45bf9737ab077124327696aacd58127f43824b14))
- Take the published spec of 2026-12-29: new words for a low ISP proxy confidence ([`0439251`](https://github.com/internetdata/sdk-zig/commit/04392513e201041a8d1ad1752ca1f708aad86287))

## 3.6.1 - 2026-12-29

### Fixes

- Fail a host name a search domain cannot take as `error.Network`, not a crash ([`5f4f8f5`](https://github.com/internetdata/sdk-zig/commit/5f4f8f5473d20eb26ab33afe4d0f12a62e8eea69))
- Connect to an IPv6 address in an http base URL or download link ([`8bd9575`](https://github.com/internetdata/sdk-zig/commit/8bd9575e01ab7e862cb1f14d43135e41425dd0d1))
- Refuse a base URL whose password holds a raw `/`, `?` or `#` ([`e85978c`](https://github.com/internetdata/sdk-zig/commit/e85978c9950938f4418b3acd273a6bc42fe30f95))
- Open a download link with an empty port, and refuse a host no resolver takes ([`a033a83`](https://github.com/internetdata/sdk-zig/commit/a033a83bd32c5d6f4c8870cbd9ba038c36bbdb57))

## 3.6.0 - 2026-12-28

### Features

- Type how a residential or mobile proxy matched ([`ba2e036`](https://github.com/internetdata/sdk-zig/commit/ba2e036a36ace40edaff55b8416d87712fbf4432))

### Fixes

- Keep over-long batch lines from failing the addresses sent with them ([`79005a4`](https://github.com/internetdata/sdk-zig/commit/79005a45539ceb85a1ff156aa685a64e09f2c74e))
- Fail a host name the resolver cannot take as `error.Network` too ([`06f1063`](https://github.com/internetdata/sdk-zig/commit/06f1063acfbe20049412f42048bcc0415ff0eec8))

## 3.5.1 - 2026-12-27

### Fixes

- Fail a download link that is no whole http or https URL as a server error ([`034f78d`](https://github.com/internetdata/sdk-zig/commit/034f78d173931745877867db3e017eed5f567d78))
- Keep a batch entry's error from repeating text that is no address ([`860ea9a`](https://github.com/internetdata/sdk-zig/commit/860ea9a749a6e9628a5d271caf9a16f69dbcbd54))

## 3.5.0 - 2026-12-26

### Features

- Read a place's region and coordinate precision (API spec 2026.12.25) ([`81b280f`](https://github.com/internetdata/sdk-zig/commit/81b280f3de26c2620261f8565055291cfc1b77bd))

### Fixes

- Fail a host name over 255 bytes as `error.Network` instead of crashing ([`bc7af0a`](https://github.com/internetdata/sdk-zig/commit/bc7af0a532a557ec9b19ab6d5c48e28535d6c37c))
- Keep the API key and a base URL's login out of a printed client and browser links ([`f7cb5fd`](https://github.com/internetdata/sdk-zig/commit/f7cb5fd1c797c8b2003dc5b24899f664a952add1))
- Read an IPv4 part with a leading zero as no address, as the API does ([`e8f1790`](https://github.com/internetdata/sdk-zig/commit/e8f1790313121417237a997c9049cf3d3f69a1b1))
- Refuse a lookup answer that sends null where the spec allows none ([`ae6b220`](https://github.com/internetdata/sdk-zig/commit/ae6b220157f0b8e0c7aa40e55f3e96c0a0f4a0b8))

## 3.4.4 - 2026-12-24

### Fixes

- A connection whose write failed is closed rather than reused ([`f996cbb`](https://github.com/internetdata/sdk-zig/commit/f996cbb6c23e0ed9785001dd9d161082b7ea4616))
- An address no request can carry as written is refused alone and sent whole ([`72aad2f`](https://github.com/internetdata/sdk-zig/commit/72aad2f29a26a21af4a088d23e7dd6d8ce301372))
- A concurrency of 0 is refused when the client is built, under ReleaseFast too ([`2c839db`](https://github.com/internetdata/sdk-zig/commit/2c839db061a393b073c1fde3a381c67c9c5e25ff))
- Cache: a ttl past 292 years is kept as that, never overflowing ([`8b5657c`](https://github.com/internetdata/sdk-zig/commit/8b5657cc46a8a0c27e047cd73a58c87f01c402b0))
- An empty Location on a download redirect is a retried server error, never the link ([`26f4162`](https://github.com/internetdata/sdk-zig/commit/26f41621b6360acf88886e1ef49f6bdbcf478eae))

## 3.4.3 - 2026-12-23

### Fixes

- Judge a zoned IPv6 address without its zone ([`f44825f`](https://github.com/internetdata/sdk-zig/commit/f44825ff2f06956365869756d9789ac41d931666))
- Cache: one entry for every spelling of an IPv6 address ([`1230fd0`](https://github.com/internetdata/sdk-zig/commit/1230fd0ab97048772348d550a09be14f1eb4acf4))
- Cache: never mix an address's answer with another's user agent ([`ebab949`](https://github.com/internetdata/sdk-zig/commit/ebab94916e8e8872efb44061d10e90ad0a238fee))
- Refuse a malformed IPv6 address rather than rewrite it ([`ccb9ffc`](https://github.com/internetdata/sdk-zig/commit/ccb9ffce946b4a1e8ed111190b3cd621202e7202))
- Spec 2026.12.22.2: a spent quota, and is_tor as any Tor node ([`0be7273`](https://github.com/internetdata/sdk-zig/commit/0be72736b8babfc0339d56bba3c6d3042ec1a700))

## 3.4.2 - 2026-12-22

### Fixes

- Diagnostics holds 256 bytes of the API's message: 128 cut the keyless sign-up link ([`1777fdc`](https://github.com/internetdata/sdk-zig/commit/1777fdcb34fabda785232257cbc9382da4f7b2fe))
- Re-pin the spec to 2026.12.19: other_origins items are int64 ([`dc844ac`](https://github.com/internetdata/sdk-zig/commit/dc844ac4b8128aeb33984a3bcef11223ab051af4))
- Spec 2026.12.22: the 429 for a day's keyless lookups, and how sure a confidence is ([`68c3511`](https://github.com/internetdata/sdk-zig/commit/68c35111275f439808617727c0fe7f505139fafc))

## 3.4.1 - 2026-12-18

### Fixes

- Refuse a string member served as an array of byte values ([`c75f29a`](https://github.com/internetdata/sdk-zig/commit/c75f29ae21e6dd56b32adcf9262c2f8da135a800))
- Fail at once on an answer in an encoding the request did not offer ([`7b8f30b`](https://github.com/internetdata/sdk-zig/commit/7b8f30bc1fd799b5d992ba26cadcd078657446b1))

## 3.4.0 - 2026-12-16

### Features

- Read IP Place: is_place and place, its point null where unknown ([`88696a3`](https://github.com/internetdata/sdk-zig/commit/88696a349469b7c7ac798c2ba30699d48ff6f7cc))

### Fixes

- Capped answer: the message says the organization's quota is used up ([`61797c8`](https://github.com/internetdata/sdk-zig/commit/61797c8a1c46f0aace137b9e793bb292b3f63981))
- Spec 2026.12.16: IP Place's is_place and place ([`9842738`](https://github.com/internetdata/sdk-zig/commit/9842738c0ef776ed7cf86b264558318080674b6b))
- Spec 2026.12.14.2: what a paid plan answers, with no plan named ([`6f63d61`](https://github.com/internetdata/sdk-zig/commit/6f63d61a6866bfe0f9af80d97bcc89e6040238d1))
- Spec 2026.12.14: an ISP proxy's medium confidence, reworded ([`145be85`](https://github.com/internetdata/sdk-zig/commit/145be85d5cd77fdd325728a2be404c04a45c62b9))
- Spec 2026.12.12.2: two response examples follow what the API answers ([`c53d09c`](https://github.com/internetdata/sdk-zig/commit/c53d09c3303ad508ed08cde20cbe8ac41bd7e579))

## 3.3.0 - 2026-12-11

### Features

- Read the domains an organization's IP ranges are listed under: ip_ranges.domains and a range's domain ([`91783d4`](https://github.com/internetdata/sdk-zig/commit/91783d425346b278e5165727c8efa975be2ae293))

## 3.2.0 - 2026-12-05

### Features

- Read whether an address is an ISP proxy: is_ispproxy and ispproxy ([`e3fd740`](https://github.com/internetdata/sdk-zig/commit/e3fd740550a3727162f801475fd82431dbb8e939))

### Fixes

- Docs: a free key answers the basics on its quota, and examples pass a key ([`1ade34f`](https://github.com/internetdata/sdk-zig/commit/1ade34f6fe5f32579760299096981b69c0856fe7))

## 3.1.0 - 2026-12-03

### Features

- Add reverse_ip, reverse_asn, reverse_ns, reverse_mx and a domain's company; deprecate hosted_domains and cohosted_domains ([`d141738`](https://github.com/internetdata/sdk-zig/commit/d14173862f3e237f8753390f9cd446c935b156f3))

## 3.0.0 - 2026-11-29

### Breaking changes

- Raise quota_exceeded on an answer with cap_reached, carrying the answer ([`8123fb9`](https://github.com/internetdata/sdk-zig/commit/8123fb9d0ad82c7b9f871b7c953188b09fe39554))
- Read the eight flags, asn.type, company and abuse as null when left out ([`31c6004`](https://github.com/internetdata/sdk-zig/commit/31c6004920303de8a28e7958152eaa55cca2e54e))
- Re-pin the spec to 2026.11.29, which drops trial_expired from every answer ([`df113ef`](https://github.com/internetdata/sdk-zig/commit/df113ef6fb39191f184120eeba7c7b8e556a835e))

## 2.20.0 - 2026-11-29

### Fixes

- Read a lookup answer without company or abuse ([`6a0b75c`](https://github.com/internetdata/sdk-zig/commit/6a0b75cf0955576d78db9a19c408aeaa24fec4fe))
- README: what a lookup without a key answers ([`d7d5bbe`](https://github.com/internetdata/sdk-zig/commit/d7d5bbed456a2b8833d0df097f177f9aa04d6d36))

## 2.19.0 - 2026-11-26

### Fixes

- Read a keyless answer without the bot, carrier, satellite and service flags ([`998b187`](https://github.com/internetdata/sdk-zig/commit/998b187a0cb8eec71c62342192a2f72fc38dd38b))

## 2.18.1 - 2026-11-26

### Fixes

- Refuse a user agent on the AS, domain and entitlement calls ([`11e6c95`](https://github.com/internetdata/sdk-zig/commit/11e6c9509b1420aeab7e53787febd5dce1620020))

## 2.18.0 - 2026-11-25

### Features

- Send a visitor's user agent with a lookup, myIp or a batch ([`914916b`](https://github.com/internetdata/sdk-zig/commit/914916b826fee5cf0899ea01fe85eb903d01fe22))

### Fixes

- Re-pin the spec to 2026.11.25: the Data plan, a key per quota ([`727dc8f`](https://github.com/internetdata/sdk-zig/commit/727dc8f2a31000511714d36373ad3fcb2c9b02e5))

## 2.17.0 - 2026-11-24

### Features

- Refuse a first_seen or last_seen that is no YYYY-MM-DD date ([`ae128b4`](https://github.com/internetdata/sdk-zig/commit/ae128b4fbb172d3351b6c01fa8162c6d11d13952))

## 2.16.1 - 2026-11-23

### Fixes

- Comments: whose bot an unverified address claims, on spec 2026.11.22 ([`977eaec`](https://github.com/internetdata/sdk-zig/commit/977eaec13028c4fd2eecb401d532cb8dad0ad9c0))

## 2.16.0 - 2026-11-22

### Features

- Read whether a bot uses an address, and whose: is_bot and bot ([`1140abe`](https://github.com/internetdata/sdk-zig/commit/1140abead8e946faef715079d5a5fca64bd9eaa2))

### Fixes

- Comments: the free plan counts its trial by the UTC month ([`8dbc3fd`](https://github.com/internetdata/sdk-zig/commit/8dbc3fd9103770014ebc82dd92721c1336e6f32c))

## 2.15.0 - 2026-11-20

### Features

- Read a paid domain answer's hosting, co-hosted domains, home page, redirects and backlinks ([`c804fa8`](https://github.com/internetdata/sdk-zig/commit/c804fa8a8e45441a45e8022bb860fe255a6501fd))

## 2.14.3 - 2026-11-20

### Fixes

- Re-pin the spec to 2026.11.20: the free trial without a count or period ([`b60272c`](https://github.com/internetdata/sdk-zig/commit/b60272c655eba1474b021911b0ac2ae2be64c93c))

## 2.14.2 - 2026-11-19

### Fixes

- Cache a spent trial's or a reached cap's answer for a minute at most ([`11e6a35`](https://github.com/internetdata/sdk-zig/commit/11e6a357be65c0d68360a1ddedc87bf46d3a7fb9))

## 2.14.1 - 2026-11-18

### Fixes

- Integration: a bogon carries no cap_reached either ([`5a29556`](https://github.com/internetdata/sdk-zig/commit/5a29556bd9db864f252d1e87e3f7ba41113fd859))
- Re-pin the spec to 2026.11.17 as republished: KEY_OVER_HTTP on the account 403 ([`72cce9e`](https://github.com/internetdata/sdk-zig/commit/72cce9e8ab78c269944e9a9ee73fd5d64a4486f2))

## 2.14.0 - 2026-11-17

### Features

- Read cap_reached on a paid answer past its overage cap ([`8f664f5`](https://github.com/internetdata/sdk-zig/commit/8f664f517b08be4d17beb2b5c359442c84064679))

## 2.13.0 - 2026-11-16

### Features

- Read an AS's rank, neighbors and hosted domains, and the plan's name ([`9bffe47`](https://github.com/internetdata/sdk-zig/commit/9bffe47cd6b4d38522dd25200dfdabf30bde5acf))

## 2.12.0 - 2026-11-15

### Features

- Read hosted_domains' 10 most popular domains ([`7db6b87`](https://github.com/internetdata/sdk-zig/commit/7db6b8795fdfc5ea4c809efdc0a1ba371fde478b))

## 2.11.1 - 2026-11-14

### Fixes

- Re-pin the spec to 2026.11.13 as republished: the ip.lookup scope 403 ([`c1d6df5`](https://github.com/internetdata/sdk-zig/commit/c1d6df592d9d4c7110cbc8713638992a1586d9d1))

## 2.11.0 - 2026-11-13

### Features

- Look up an address, an AS or a domain, on api.internetdata.io ([`500f7f2`](https://github.com/internetdata/sdk-zig/commit/500f7f23862f35e62872e656b3815850e57f25da))

## 2.10.1 - 2026-11-09

### Fixes

- Re-pin the spec to 2026.11.08: the token and revoke descriptions ([`1e09027`](https://github.com/internetdata/sdk-zig/commit/1e090273e30d5c9a7fa64aa3cd334bcc9339c8e3))

## 2.10.0 - 2026-11-07

### Features

- Download a named build: CallOptions.build reaches downloadUrl, download and downloadBytes ([`9d49c0b`](https://github.com/internetdata/sdk-zig/commit/9d49c0bcd775b9408e81c180dbf812e334f1e0fd))

## 2.9.4 - 2026-11-06

### Fixes

- End a device poll once its wait runs to the deadline ([`ef5e53a`](https://github.com/internetdata/sdk-zig/commit/ef5e53a5a5589727859cce79193427361ca26354))
- Re-pin the spec to 2026.11.05: the download's build parameter ([`00033ff`](https://github.com/internetdata/sdk-zig/commit/00033ffaa200dbc180f7aab02d43a0cb7f23cef8))

## 2.9.3 - 2026-11-03

### Fixes

- Re-pin the spec to 2026.11.02: ID and IDs in its descriptions ([`1be198e`](https://github.com/internetdata/sdk-zig/commit/1be198e4b3a6d53a3437f01a667c2fee87063e26))
- Write ID and IDs in prose, never id or ids ([`1ae3696`](https://github.com/internetdata/sdk-zig/commit/1ae3696b897ff37dd5b307bf8e0686c46365aaa6))

## 2.9.2 - 2026-10-28

### Fixes

- Refuse a date out of its form, or a sample row that is no object ([`91518fe`](https://github.com/internetdata/sdk-zig/commit/91518fe46735affcc0a224258384ea8e6612a447))

## 2.9.1 - 2026-10-21

### Fixes

- Re-pin the spec to 2026.10.21: a 403 for a refused address ([`460f0ef`](https://github.com/internetdata/sdk-zig/commit/460f0efd096ab4064cc644b6bfdbce8c312033db))

## 2.9.0 - 2026-10-19

### Features

- Build on Zig 0.17.0 as well as 0.16.0 ([`85685c6`](https://github.com/internetdata/sdk-zig/commit/85685c658e41e429fa07772f4866d3b7bcbcd573))

## 2.8.1 - 2026-10-18

### Fixes

- Re-pin the spec to 2026.10.18: client_id_issued_at is int64 ([`2fcce32`](https://github.com/internetdata/sdk-zig/commit/2fcce32015d868e20dcaf37852f3abf73833f59d))

## 2.8.0 - 2026-10-18

### Features

- Add oauth().register, for RFC 7591 dynamic client registration ([`8899a69`](https://github.com/internetdata/sdk-zig/commit/8899a699c917b9cc1d0443dbde5009f3a07051bc))

## 2.7.1 - 2026-10-17

### Fixes

- Refuse a numeric string where a number is due ([`8b6ee98`](https://github.com/internetdata/sdk-zig/commit/8b6ee981ad77157f50ad7b697f22f5e08b89eb7a))

## 2.7.0 - 2026-10-17

### Features

- Re-pin the spec to 2026.10.16: dynamic client registration ([`25b6935`](https://github.com/internetdata/sdk-zig/commit/25b69358c7bca776f02f99c8c7105a65adff12dc))

## 2.6.5 - 2026-10-16

### Fixes

- Re-pin the spec to 2026.10.15: three descriptions in US spelling ([`40be0b1`](https://github.com/internetdata/sdk-zig/commit/40be0b18778c08274dc5e156aab5dbe2e1f838bd))

## 2.6.4 - 2026-10-15

### Fixes

- Retry an unreadable answer to OAuth discovery and device authorization ([`7cc1db2`](https://github.com/internetdata/sdk-zig/commit/7cc1db2ea49bc06ab4e886d4e25fcdbc77884a05))

## 2.6.3 - 2026-10-13

### Fixes

- Re-pin the spec to 2026.10.13: Open databases come with a license ([`88700b2`](https://github.com/internetdata/sdk-zig/commit/88700b2571ae0c3090ef2000673b98d89c371a03))

## 2.6.2 - 2026-10-11

### Fixes

- Read Retry-After as digits or an RFC 9110 date in GMT ([`d06c9bc`](https://github.com/internetdata/sdk-zig/commit/d06c9bcd68083270f087d02d9fb5e28b60ccac2d))
- Refuse a key holding a control character, and retry an unreadable 2xx ([`3a3d61e`](https://github.com/internetdata/sdk-zig/commit/3a3d61e882965820c8ada585b07b8bd9037537b0))

## 2.6.1 - 2026-10-10

### Fixes

- Re-pin the spec to 2026.10.09: rotating a key needs apikeys.reveal ([`b1d81da`](https://github.com/internetdata/sdk-zig/commit/b1d81da13e5f4a6e51d9212a9e691fcfcf1ba494))

## 2.6.0 - 2026-10-09

### Features

- Re-pin the spec to 2026.10.08, adding the Open databases' open flag ([`c6e667b`](https://github.com/internetdata/sdk-zig/commit/c6e667b2b55ede9b7207abded38a5fac9cf2f911))

## 2.5.2 - 2026-10-04

### Fixes

- Re-pin the spec to 2026.10.03: metadata needs no license ([`6dcedbb`](https://github.com/internetdata/sdk-zig/commit/6dcedbbdb5752821c94a617537661936f5842907))

## 2.5.1 - 2026-10-03

### Fixes

- End the device poll's sleep at its deadline, and refuse a bad timeout first ([`013ec28`](https://github.com/internetdata/sdk-zig/commit/013ec280514c797d909a565f6a6ce18445e6b18e))
- Wait out a Retry-After past 2^31 - 1 ms on the client's own backoff ([`78d5ebe`](https://github.com/internetdata/sdk-zig/commit/78d5ebe1f7c42837aa830315496e9920fcda60b9))

## 2.5.0 - 2026-09-30

### Features

- Add the authorization code sign-in, with PKCE ([`8cd535d`](https://github.com/internetdata/sdk-zig/commit/8cd535d523373f4629679f7c4885674b96938b72))

## 2.4.0 - 2026-09-27

### Features

- Re-pin the spec to 2026.09.26, adding its evaluation-sample fields ([`bd0bddc`](https://github.com/internetdata/sdk-zig/commit/bd0bddc2355361534aa6569b3ef403536f25a480))

## 2.3.0 - 2026-09-21

### Features

- Add client.oauth(), the device-flow sign-in, on the 2026.09.21 spec ([`b3f74ce`](https://github.com/internetdata/sdk-zig/commit/b3f74cea47ded6c50aa49b696381f42225348e2f))
