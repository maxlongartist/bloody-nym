# Bloody Nym

A macOS front end for [NymVPN](https://nym.com), forked from
[`nymtech/nym-vpn-client`](https://github.com/nymtech/nym-vpn-client) and written in
[Blood](https://blood-lang.org). It reproduces the NymVPN 2026 home screen (connection arc,
status pills, mode selector, bottom drawer, profiles, settings and server picker) and adds
server quality features the stock app lacks:

- **Ping per server** — TCP connect latency measured from this Mac.
- **Reputation clearly visible** — performance tier, uptime and load badges.
- **Disconnect reliability** — local ledger of successes and drops per gateway; flaky
  servers are penalised and hidden from Recommended.
- **Bloody score** — one sortable 0–100 number combining reputation, latency and your own
  connection history.
- **Smart Auto connect** — picks the best recommended entry and exit, preferring different
  countries; presets: Fastest, Auto, Anonymous (Mixnet), Random.

| Home (disconnected, pinged) | Server picker | Settings | Profiles |
|---|---|---|---|
| <img src="docs/home.png" width="220"> | <img src="docs/servers.png" width="220"> | <img src="docs/settings.png" width="220"> | <img src="docs/profiles.png" width="220"> |

## How it works

Bloody Nym does **not** rewrite Nym's VPN engine, and it does not modify any Nym binary:

```
Blood UI + scoring (core.blood, logic.blood, main.blood)   ← this fork, Blood 0.0.25
        │ execs (8 s timeout on reads)
        ▼
official signed nym-vpnc 2026.18.0 (net.nymtech.vpn.cli)   ← bundled, signature verified
        │ XPC + gRPC
        ▼
NymVPN root daemon net.nymtech.vpn.daemon                  ← installed by NymVPN
```

- The daemon only accepts XPC clients signed with Nym's Developer ID team
  (`VW5DZLFHM5`). The official `nym-vpnc` CLI is signed with exactly that identity, so
  Bloody Nym uses it as the bridge. `install.sh` verifies the signature and never
  re-signs the binary (`codesign` is run on the app bundle without `--deep`).
- No daemon flags, LaunchDaemons or Nym source files are changed.
- Gateway list data is fetched through `nym-vpnc gateway list` and cached in
  `~/Library/Application Support/Bloody Nym/gateways_<kind>.txt`. Repo seeds live in
  `seed/` and are copied into the app bundle as a first-run fallback. Use **Reload server
  directory** in Settings to refresh from the daemon; reads time out after 4–6 s instead of
  freezing the UI while the daemon refreshes its directory.
- Local state is `~/Library/Application Support/Bloody Nym/state.json` (selection, preset,
  toggles, ping cache, reliability ledger).

## Scoring

```
reputation = 70·tier(High/Medium/Low) + 20·uptime% + 10·load(Low/Medium/High)
ping points: ≤25 ms 100 · ≤50 92 · ≤100 80 · ≤150 68 · ≤250 48 · ≤400 28 · >400 10
             unreachable 0 · not measured 30
reliability = 100 · connects / (connects + 3·drops)     (100 when no history)
Bloody score = (60·reputation + 25·ping + 15·reliability) / 100
```

- **Recommended** = High performance, ≥99% uptime, Low load, zero recorded drops, ping
  measured as reachable and ≤450 ms.
- A dropped connection penalises both gateways involved. Failover and connect errors are
  recorded too; a user-initiated Disconnect is **not** penalised.
- **Latency probes**: TCP connect to the gateway's IPv4 address on the first reachable port
  of `443, 9000, 2222, 1789`, with a 650 ms timeout, run 8 at a time. ICMP is not used
  (Nym gateways block it). Pings run when disconnected because traffic while connected is
  routed through the tunnel; existing measurements stay visible while connected.

## Requirements

- macOS 15+ on Apple Silicon (Blood 0.0.25 target).
- [Blood](https://github.com/anomalyco/blood) 0.0.25 (`~/.blood/bin/blood` or `blood` on
  `PATH`).
- NymVPN installed (the root daemon `net.nymtech.vpn.daemon` must be present; keep the
  official `/Applications/NymVPN.app` if you want the daemon, or install the daemon from an
  official package).
- The official signed `nym-vpnc` 2026.18.0 is downloaded and bundled by `install.sh`; you
  can supply an already-extracted binary with `NYM_VPNC_BIN=/path/to/nym-vpnc`.

## Build and install

```sh
cd bloody-nym
./install.sh
open "/Applications/Bloody Nym.app"
```

`install.sh` accepts `BLOOD=/path/to/blood`, `NYM_VPNC_BIN=/path/to/nym-vpnc` and
`INSTALL_DIR=/path` (falls back to `~/Applications` if `/Applications` is not writable).
Uninstall by deleting `/Applications/Bloody Nym.app` and
`~/Library/Application Support/Bloody Nym`.

## Using it

- **Home**: big status arc + protection label + timer; pills for Ping, Reputation and
  Reliability; dVPN / Mixnet mode selector; Exit server row (tap to open the picker);
  drag handle expands Entry + Exit; Connect / Cancel / Disconnect pill button. When already
  connected by another client, the home row shows the active gateways from `nym-vpnc status`.
- **Server picker**: Exit/Entry segmented control, search, Recommended-only chip, Ping top
  12, Auto row, score/rank, ping ms, HIGH/MEDIUM/LOW badge, TOP PICK and FLAKY warnings,
  local history line. Tap a row to select it; switching while connected reconnects cleanly.
- **Presets** (sliders icon): Fastest, Auto, Anonymous, Random.
- **Settings** (gear): mode, current profile, toggles from above, reliability ledger
  summary/reset, daemon version, engine path, reload directory, explanation of the score.

## Verification

```sh
cd bloody-nym
~/.blood/bin/blood check
~/.blood/bin/blood test    # 11 tests: parsing, scoring, IPv6 status parsing, JSON round-trip
```

End-to-end checks were also run against a fake `nym-vpnc` harness (gateway list, selection,
connect, unexpected drop, clean disconnect, reset, Mixnet preset) and against the live Nym
daemon for listing, status parsing, bundled `nym-vpnc`, and the bundled seed directory.
Screenshots in `docs/` are real captures from the built app.

Developer-only environment hooks used for verification:

| Variable | Effect |
|---|---|
| `BLOODY_NYM_VPNC` | Override `nym-vpnc` binary path (default bundled path / `/usr/local/bin`) |
| `BLOODY_NYM_SEED_DIR` | Directory containing `seed_<kind>.txt` fallbacks |
| `BLOODY_NYM_SCREEN` | Start on `servers`, `entry`, `settings`, `profiles`, or `expanded` |
| `BLOODY_NYM_SHOT` + `BLOODY_NYM_SHOT_DELAY_MS` | Save a PNG frame and quit (default delay 1800 ms) |

## Limitations and security notes

- Blood is early pre-alpha; its crypto/TLS is unaudited. Bloody Nym uses only Blood's
  native UI, filesystem, process and TCP networking for latency probes — no cryptography
  or TLS in Blood. VPN transport and credentials stay in Nym's signed binaries/daemon.
- macOS Apple Silicon only; the app is ad-hoc signed locally, not notarized.
- Account, purchase, subscription, device pairing and account credentials remain in the
  official NymVPN app/daemon; Bloody Nym deliberately reuses the existing daemon session.
- `nym-vpnc` is pinned to 2026.18.0, matching the installed NymVPN daemon protocol.
- Ping measurements need a disconnect to be true client-to-gateway RTTs. While connected
  they are suppressed; cached pings remain visible with a note in the picker.
- Some gateways may block all probed TCP ports; they show a timeout and are excluded from
  Recommended.
- No split tunnelling, DNS, kill-switch, ad-block or bridge configuration UI yet; those
  settings remain changeable through the official app or `nym-vpnc` directly.

## Licence

GPL-3.0, same as the upstream `nym-vpn-client` repository. Bloody Nym is a fork; Nym,
NymVPN and the NymVPN logo are trademarks of Nym Technologies SA. The bundled `nym-vpnc`
binary is redistributed unmodified from Nym's signed 2026.18.0 release; the installer
downloads it from Nym's GitHub release.
