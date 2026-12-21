# Crafted Adventure Loader

Crafted Adventure Loader is a browser-operated trading companion for the
Pokémon Cable Club. It brings trainer profiles, team building, trades, and a
persistent collection together in one portal designed for a Raspberry Pi and
Game Boy link cable.

![Trade Center showing Squirtle and Pikachu in a side-by-side offer, with the outgoing slot highlighted](docs/screenshots/02-trade-offer.png)

## Get started

Install the Ruby dependencies and start the local simulator.

```sh
bundle install
CRAFTED_ADVENTURE_SIMULATION=1 bundle exec rackup -o 127.0.0.1
```

Open `http://127.0.0.1:9292`. Create a trainer profile, save a team, and
choose the peer game to start a session. The simulator accepts a peer party
as JSON and lets you stage, cancel, confirm, and complete trades in the
browser. The database lives in `local/trades.sqlite3` by default. Set
`CRAFTED_ADVENTURE_DB` to use a different file.

### Import game catalogs

The Pokémon builder and name display use locally generated catalogs for
English Red, Blue, Gold, Silver, and Crystal. Put the `pokered`, `pokegold`,
and `pokecrystal` pret checkouts under `../../pret` or set `PRET_ROOT`
to their parent directory.

```sh
bin/import_catalog
PRET_ROOT=/path/to/pret bin/import_catalog red silver crystal
```

Catalogs are written to `local/catalogs/`. They include species, names,
base stats, moves, items, learnsets, and evolution rules. Keep private saves,
ROMs, captures, and generated game data under `local/`.

### Show local sprites

The running portal uses the same `PRET_ROOT` to load Pokémon portraits,
party icons from Crystal, and trainer portraits from the checkouts. For
example, start it with `PRET_ROOT=/.code/repos/pret bundle exec rackup` if
your checkouts live there. The portal keeps its text labels when a sprite
or checkout is missing.

## Your trading workflow

- **Build a team.** Create a trainer profile, use derived stats or the shiny DV
  preset, and edit the underlying record fields. Save a team for reuse or
  assemble one from your collection.
- **Review both parties.** Select a slot and confirm or cancel the offer. The
  session updates the working party after each completed trade.
- **Keep your collection.** Original trainer names and IDs travel
  with each Pokémon. End the session to archive the final party or save it as another team.
- **Handle evolution and interrupted trades.** Choose a move to replace or skip
  the new move after trade evolution. If a confirmed trade disconnects before
  its outcome is recorded, reopen the session to reconcile it.

| Pokémon builder | Final party |
| --- | --- |
| ![Pokémon builder showing a Charmander sprite preview, editable record fields, and the team draft](docs/screenshots/01-pokemon-builder.png) | ![Final party with Pokémon sprites and the save team form](docs/screenshots/03-completed-trades.png) |
| **Collection** | **Mobile reconciliation** |
| ![Trade dashboard with selectable Pokémon sprite tiles and trainer portraits](docs/screenshots/04-collection.png) | ![Mobile trade screen showing the Pokémon involved and both outcome buttons](docs/screenshots/05-mobile-reconciliation.png) |

### Emulator capture replay

![Trade Center reviewing an offer from an emulator capture replay](docs/screenshots/06-emulator-capture-replay.png)

The portal can also drive a pair of linked SameBoy instances from the browser
and record receipts when the stock games save. [Run a live emulator session](RESEARCH.md#control-a-linked-emulator-from-the-portal)

## Deploy the portal

The [systemd service](deploy/crafted-adventure-loader.service) and
[Puma configuration](deploy/puma.rb) run the portal in a single process.
Install the application in `/opt/crafted-adventure-loader`, create the
`crafted-adventure` service account, and run `BUNDLE_WITHOUT=test bundle install`
using the Ruby available to that account. Place the generated catalogs in
`/var/lib/crafted-adventure-loader/catalogs/`. Systemd manages the state
directory, where the service stores its SQLite database.

The service binds to loopback by default. Set deployment settings in
`/etc/crafted-adventure-loader.env`. To enable the network setup page on a
NetworkManager host, set `CRAFTED_ADVENTURE_WIFI_INTERFACE` and
`CRAFTED_ADVENTURE_NETWORK_PASSWORD` and grant the service account
permissions for connection changes and checkpoints. Sign in as `admin` with
the configured password. Use HTTPS when entering credentials over a shared
network. After switching Wi-Fi modes, reconnect and confirm within two
minutes to keep the change. [NetworkManager checkpoint API](https://networkmanager.dev/docs/api/latest/gdbus-org.freedesktop.NetworkManager.html)

## Development

```sh
bundle exec rake test
BROWSER_SPECS=1 bundle exec rspec
```

The default tests use synthetic fixtures. Browser specs require Chromium and
ChromeDriver and write PNGs to `local/screenshots/`. Override their paths with
`CHROMIUM_BINARY`, `CHROMEDRIVER`, or `SCREENSHOT_DIR`.

- [Milestones and verification](MILESTONES.md)
- [Protocol references, emulator tools, and bench procedure](RESEARCH.md)
