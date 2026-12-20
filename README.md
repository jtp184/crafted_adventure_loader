# Crafted Adventure Loader

A Raspberry Pi 4 will act as the other player at the Pokémon Cable Club. A real Game Boy Color connects by link cable. From a browser, the player picks a trainer and party, offers Pokémon, confirms trades and manages a persistent collection.

**Status — the browser simulator supports persistent trades.** Catalogs and exchange buffers have been checked against all five English ROMs. The linked emulator harness exercises serial buffer transfers for all 25 ordered pairings. Cartridge-to-portal trading and Pi bench validation remain open. Read [RESEARCH.md](RESEARCH.md) for the compatibility matrix, assembly references, hardware inventory and bench procedure.

## Decisions to carry forward

- Support English Red, Blue, Gold, Silver and Crystal from the first design, including Time Capsule in both directions. Trading only. No battles.
- Prioritize a Pi 4 alone. Keep a Pico as a fallback if measured link timing requires it. The first physical endpoint is an English Silver cartridge on a GBC.
- Provide all appliance controls in the browser over either an existing Wi-Fi network or a Pi-hosted access point. Physical buttons and e-ink are optional later additions.
- Allow multiple trainer profiles, portal sprites and arbitrary representable Pokémon values. Keep original trainer metadata when ownership changes. Warn about conversion losses and game restrictions without imposing a legality filter.
- Keep reusable teams separate from the live party. Archive every completed receipt, including Pokémon subsequently traded away. Allow players to save the final party or start fresh next time.
- Prepare for eventual open source distribution. Keep private saves, ROMs, captures, extracted assets and generated catalogs out of Git. No license has been chosen.

## Run locally

From the repository root, install the Ruby dependencies and run the RSpec suite.

```sh
bundle install
bundle exec rake test
bin/import_catalog
PRET_ROOT=/path/to/pret bin/import_catalog red silver crystal
```

The default RSpec suite uses synthetic fixtures and runs without ROMs, pret checkouts, a browser or a cable. The importer reads the
three pret checkouts from `../../pret` by default. With no game arguments it
writes one JSON catalog per supported English version under the ignored
`local/catalogs/` directory. Catalogs include the source revision, ROM SHA-1 when a matching-named file is
present, species IDs and name-table gaps, character aliases, base stats, types,
moves, item names, learnsets, evolution rules and source paths for front sprites.
Sprite paths point into the local pret checkout.
Keep other private saves, assets and captures under `local/`.

Require `lib/crafted_adventure_loader` and use
`CraftedAdventureLoader::RecordCodec.new(game: :silver, kind: :party)` to decode
or encode a record. The decoded hash uses big-endian integers for multibyte
numeric fields, four DVs in Attack, Defense, Speed and Special order, and four
PP entries with `remaining` and `ups` values. Use
`CraftedAdventureLoader::NameCodec.new(catalog.fetch(:charmap))` on OT and
nickname bytes individually. Read JSON with symbolized keys when loading a
catalog from disk. Decoding a name returns both its display text and original
bytes so padding and unknown characters can be preserved.

| First milestone acceptance check | Gen I | Gen II |
|---|---|---|
| Box record round-trips byte for byte | 33 bytes | 32 bytes |
| Party record round-trips byte for byte | 44 bytes | 48 bytes |
| Wrong length rejected, unusual in-range fields preserved | Red, Blue | Gold, Silver, Crystal |

### Browser simulator and screenshots

```sh
CRAFTED_ADVENTURE_SIMULATION=1 bundle exec rackup -o 127.0.0.1
```

Open `http://127.0.0.1:9292`. Save a trainer, build or paste a team, and open
a session. To simulate a peer, paste a party and select a slot. After each
completed trade the session appends the received Pokémon to the working party
and writes a receipt. Trade evolution fills empty move slots at the current
level and prompts for a replacement or skip if all slots are occupied.
End the session to archive the final party and save it
as a reusable team. The default database is `local/trades.sqlite3`. Set
`CRAFTED_ADVENTURE_DB` to choose a separate database.

Run the Chromium workflow specs with Chromium and a matching ChromeDriver installed.

```sh
BROWSER_SPECS=1 bundle exec rspec
```

Use `CHROMIUM_BINARY` and `CHROMEDRIVER` to override the executable paths. The
browser specs create temporary databases and synthetic catalogs, then write
desktop and mobile PNGs to `local/screenshots/`. Set `SCREENSHOT_DIR` to
choose another destination. Screenshots show Pokémon creation, offer review,
two completed trades, collection, and reconciliation.

### Local ROM and emulator checks

Use an isolated copy of each pret checkout when building, then verify the ROM
digest and catalog tables with `bin/verify_catalog GAME CHECKOUT`. The SameBoy
probe executes source-symbol-selected routines inside the actual ROMs using
synthetic WRAM. Build the probe using the Core objects from a local SameBoy
build and run it against a built ROM and its matching symbols.

```sh
mkdir -p local/emulator
cc -Wall -Wextra -I../SameBoy/Core tools/sameboy_probe.c \
  ../SameBoy/build/obj/Core/*.o -lm -pthread -o local/emulator/sameboy_probe
bin/verify_emulator_exchange crystal ../../pret/pokecrystal ./local/emulator/sameboy_probe
bin/verify_emulator_exchange crystal ../../pret/pokecrystal ./local/emulator/sameboy_probe time_capsule
bin/capture_emulator_matrix ./local/emulator/sameboy_probe \
  local/build/pokered local/build/pokegold ../../pret/pokecrystal
```

The matrix command runs each ROM's serial exchange routine in two connected
SameBoy instances, exchanges random, party and patch buffers in both
directions, and records 75 CSV traces under `local/emulator/traces/`. It
starts with fixed clock roles and synthetic buffers. Reception, clock
negotiation, trade confirmation and post-trade saves still need emulator
coverage.

### Replay an emulator peer in the portal

Open a native Silver-versus-Silver session in the portal. Attach a capture to
that session using its numeric ID from the URL.

```sh
bin/replay_emulator_peer SESSION_ID local/emulator/traces/silver-silver
```

Reload the session to see the decoded peer party. Stage and confirm an offer,
then choose **Complete replay trade** to record its receipt. Canceling an
offer keeps the captured peer available. Completing one consumes the snapshot
so a second trade requires a fresh capture. The trace supplies random, party
and patch bytes. Mail is empty in this replay, and completion is a browser
action. This workflow leaves live cable confirmation and cartridge saving
for the full transport.

The Chromium suite can use the actual Silver capture in its replay example.

```sh
SILVER_REPLAY_TRACE=local/emulator/traces/silver-silver BROWSER_SPECS=1 bundle exec rspec
```

To send the portal's current party through the ROM's serial routine, create
a second saved team for the peer game and pass both IDs to the emulator
runner. The portal URL contains the session ID. The peer team ID is the
value of its option in the team selector.

```sh
bin/exchange_emulator_peer SESSION_ID PEER_TEAM_ID ./local/emulator/sameboy_probe \
  local/build/pokered local/build/pokegold ../../pret/pokecrystal
```

Run the command again after completing a replay trade to exchange the current
working party. The runner compares both directions and attaches the peer data
only if the session revision still matches. It uses the ROM serial routines
with a supplied peer team and leaves the menus and save routines out of the
exchange.

### Appliance deployment

`deploy/crafted-adventure-loader.service` and `deploy/puma.rb` provide a
single-process systemd deployment. Put the application in
`/opt/crafted-adventure-loader`, create the `crafted-adventure` service
account, and install the runtime gems with `BUNDLE_WITHOUT=test bundle install`
using the Ruby available to that account. Put the generated catalogs in
`/var/lib/crafted-adventure-loader/catalogs`. Systemd manages the state
directory and the service keeps its SQLite database there.

The service binds to loopback by default. Use `/etc/crafted-adventure-loader.env`
to configure deployment-specific settings such as a Ruby executable path,
listen address, or NetworkManager interface. The service file passed
`systemd-analyze verify`, and the production Puma configuration served the
portal on the development host. Pi startup and reboot checks remain pending.

### Network setup

The portal can request Wi-Fi client or access point mode through NetworkManager.
Set `CRAFTED_ADVENTURE_WIFI_INTERFACE` and `CRAFTED_ADVENTURE_NETWORK_PASSWORD`
on a NetworkManager host whose service user has permissions for checkpoints and
connection changes. The Network setup page uses the username `admin` with that
password. Serve the portal over HTTPS when entering credentials over a shared
network. Reconnect after switching and confirm within two minutes, while the
NetworkManager checkpoint is active. The Pi boot configuration, first-run
access point and live switching still need deployment verification.
[NetworkManager checkpoint API](https://networkmanager.dev/docs/api/latest/gdbus-org.freedesktop.NetworkManager.html)

## Milestone status

| Milestone | Status |
|---|---|
| Local catalogs and record codecs | Implemented. All five ROM digests and selected tables verified. |
| Derived stats, shiny presets and Time Capsule | Implemented. SameBoy routine checks pass in both conversion directions for Gold, Silver and Crystal. |
| Party, patch, action and mail framing | Implemented and covered by RSpec. Native ROM preparation buffers match for all five games. |
| SQLite session journal and browser workflows | Implemented for simulation. Chromium verifies cancellation, two consecutive trades, original trainer identity, reusable teams and reconciliation. |
| Live link session and ordered pairing coverage | All 25 emulator pairs pass isolated serial buffer transfer. Native link captures can drive portal replay offers and receipts. Full linked trades through game menus and a live portal transport are pending. See [RESEARCH.md](RESEARCH.md#verification-status). |
| Wi-Fi client and access point | Portal controls and rollback logic implemented. NetworkManager command behavior is covered by a test double. Live deployment is pending. |
| Appliance service | systemd unit and production Puma configuration verified on the development host. Pi provisioning and reboot checks are pending. |
| Pi/Pico link transport | Pending first cable connection, timing and load measurements. |

The first cartridge demonstration should cancel an offer, complete two trades
without leaving the room, then restart the appliance and verify the final party
and receipts. The browser suite exercises the same scenario with an
explicitly simulated peer.
