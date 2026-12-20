# Crafted Adventure Loader

A Raspberry Pi 4 will act as the other player at the Pokémon Cable Club. A real Game Boy Color connects by link cable. From a browser, the player picks a trainer and party, offers Pokémon, confirms trades and manages a persistent collection.

**Status — the Ruby catalog importer and record codecs are implemented.** Game pairing, GPIO wiring and timing still need bench validation. Read [RESEARCH.md](RESEARCH.md) for the compatibility matrix, assembly references, hardware inventory and bench procedure.

## Decisions to carry forward

- Support English Red, Blue, Gold, Silver and Crystal from the first design, including Time Capsule in both directions. Trading only. No battles.
- Prioritize a Pi 4 alone. Keep a Pico as a fallback if measured link timing requires it. The first physical endpoint is an English Silver cartridge on a GBC.
- Provide all appliance controls in the browser over either an existing Wi-Fi network or a Pi-hosted access point. Physical buttons and e-ink are optional later additions.
- Allow multiple trainer profiles, portal sprites and arbitrary representable Pokémon values. Keep original trainer metadata when ownership changes. Warn about conversion losses and game restrictions without imposing a legality filter.
- Keep reusable teams separate from the live party. Archive every completed receipt, including Pokémon subsequently traded away. Allow players to save the final party or start fresh next time.
- Prepare for eventual open source distribution. Keep private saves, ROMs, captures, extracted assets and generated catalogs out of Git. No license has been chosen.

## Run the first milestone

From the repository root, install Rake and Minitest with `bundle install` if needed, then run:

```sh
rake test
bin/import_catalog
PRET_ROOT=/path/to/pret bin/import_catalog red silver crystal
```

The tests use synthetic bytes and run without game files. The importer reads the
three pret checkouts from `../../pret` by default. With no game arguments it
writes one JSON catalog per supported English version under the ignored
`local/catalogs/` directory. Catalogs include the checkout revision, ordered name
table rows with internal IDs, and all aliases from the default character map.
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

At handoff this workstation had Ruby 4.0.7, Rake 13.3.1, Minitest 6.0.0, Sinatra 4.2.2 and RGBDS 1.0.4. The sqlite3 gem was absent. These observations are not version requirements. Only Crystal had a built ROM in the sibling trees. Verify later builds against the corresponding roms.sha1.

## Subsequent milestones

1. Expand imports to base stats, moves, learnsets, items, evolutions and sprites. Add derived stats, shiny DV presets and bidirectional Time Capsule conversion tests.
2. Build a deterministic link state machine with a replay transport. Capture reference exchanges in a linked emulator. Track all 25 ordered game pairs separately for emulator and hardware results.
3. Test the Pi transport against Silver following the [bench procedure](RESEARCH.md#first-physical-bench). Measure under load before deciding on the Pico.
4. Connect the session engine to SQLite and the browser. Test cancel, stale offers, repeated trades, uncertain disconnects, restart recovery and box history. Keep serial replies independent of browser latency.
5. Package both network modes and test setup and recovery without physical controls. Extend bench coverage when Crystal and Red or Blue arrive.

The first end-to-end demonstration should cancel an offer, complete two trades without leaving the room, then restart the appliance and verify the final party and receipts. A second trade must use the updated party. A new session must still be able to load the original team.
