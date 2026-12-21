# Cable Club trading partner

For each supported mode, the first hardware test should complete two trades without leaving the room. On the second exchange, check that both parties reflect the first trade. Then disconnect, restart the Pi and verify the stored Pokémon, original trainers and trade history. Use a backed-up test save.

## Product scope

Build a browser-operated, trading-only partner for Red, Blue, Gold, Silver and Crystal. Use English fixtures to match the confirmed Silver cartridge. Support both joining an existing Wi-Fi network and hosting a Pi access point. Provide browser setup, network switching with timed fallback if the new connection is never confirmed, and a browser-only path through every trade. Buttons and e-ink can later consume the same session events.

### Compatibility matrix

| Physical cartridge | Pi identity | Room and wire format |
|---|---|---|
| Red or Blue | Red or Blue | Native Gen I Trade Center |
| Gold, Silver or Crystal | Gold, Silver or Crystal | Native Gen II Trade Center |
| Red or Blue | Gold, Silver or Crystal | Trade Center on handheld, Pi converts its Gen II party to Gen I |
| Gold, Silver or Crystal | Red or Blue | Time Capsule on handheld, Pi speaks Gen I |

Exercise all 25 ordered pairings from the outset. Track emulator and hardware outcomes separately. The portal selects both versions and the intended room. Use observed traffic to verify protocol family where possible. Do not infer a unique cartridge title from a shared handshake.

### Portal and persistence

- Save multiple trainer identities with name, numeric ID and selectable portal sprite. The stock games control room graphics locally. See pokered/data/maps/objects/TradeCenter.asm (SPRITE_RED) and pokecrystal/maps/TradeCenter.asm (SPRITE_CHRIS).
- Build a session party from saved teams, boxed individuals or freshly generated records. Allow arbitrary representable values, including inconsistent stats, level, experience, moves, PP, item, DVs, stat experience and nickname. Offer derived defaults and a shiny preset that shows DV changes. Warn about risky combinations without enforcing encounter legality. Keep structural packet limits intact.
- Snapshot the chosen team. Show both parties, current selection, confirmation and connection state. Apply swaps, evolution and item effects to the working party only. Preserve each received record in history even if traded out again. Keep history distinct from current box inventory.
- On disconnect retain completed receipts and the final party. Offer Save as team without overwriting the starting template. The next session can start independently.

## Local evidence

The sibling checkouts live under `../../pret`. Keep ROMs, saves and generated symbols outside this repository.

| Checkout | Revision | Starting point |
| --- | --- | --- |
| pokecrystal | 06ec23cce | Built pokecrystal.gbc matches the first entry in roms.sha1. A .sym file is available for debugging. |
| pokegold | 6d8b2697 | Compare engine/link/link.asm against Crystal before claiming compatibility. |
| pokered | d70d99ff | Start at engine/link/cable_club.asm for native Gen I trades. |

### Native and cross-generation references

- Red/Blue share pokered/home/serial.asm and engine/link/cable_club.asm. Trace CableClub_DoBattleOrTradeAgain (26), TradeCenter_SelectMon (312) and TradeCenter_Trade (682). Test version-specific builds separately.
- In pokegold/engine/link/link.asm compare Gen2ToGen1LinkComms (37), Gen2ToGen2LinkComms (202), Link_PrepPartyData_Gen1 (640), Link_PrepPartyData_Gen2 (810), Link_ConvertPartyStruct1to2 (930) and CheckTimeCapsuleCompatibility (1970) against Crystal.
- Time Capsule checks the entire Gen II party for newer species, newer moves and held mail. Show offending slots before connection. Test species index translation, catch rate versus held item mapping including Teru-sama replacements, types, Special stat conversion, names and DVs. Store original bytes and the converted result separately because conversion can lose information.
- Build local Ruby importers for each checkout using data/pokemon, move and item tables, character maps, graphics and build symbols. Record source revision and ROM digest with generated data. Compare importer results to built ROM tables including version differences. For public release ship original code, import instructions and synthetic fixtures. Exclude ROMs, saves, extracted graphics, generated game data and private captures by default.

### Crystal source map

Paths below are relative to pokecrystal at the revision above.

- Follow `engine/link/link.asm` from WaitForLinkedFriend (2295) through CheckBothSelectedSameRoom (2545). The console in `maps/TradeCenter.asm` invokes TradeCenter (2582). Capture both reception and console traffic.
- Read `home/serial.asm` for interrupts, byte exchange and synchronization. Record clock owner, edge timing, both data lines and pauses. Compare [Pan Docs serial transfer](https://gbdev.io/pandocs/Serial_Data_Transfer_(Link_Cable).html).
- Gen2ToGen2LinkComms (204), FixDataForLinkTransfer (615) and Link_PrepPartyData_Gen2 (869) cover the exchange. Test control-byte escaping, preambles, random data, names and mail separately from party records.
- `constants/pokemon_data_constants.asm` defines the 32-byte box and 48-byte party records. Preserve raw data alongside decoded fields. Names and original trainer names travel separately. Use the game character map. For Gen II expose DVs and stat experience, derive stats and validate shiny choices against `engine/gfx/color.asm` CheckShininess.
- LinkTrade (1694–2056) handles cancellation, removes the outgoing Pokémon, appends the incoming one, processes evolution, synchronizes a special check for Mew or Celebi, saves and jumps back to party exchange. Rebuild the party in game order before the next exchange. Test sending a middle slot.
- Treat Time Capsule as a separate protocol. Start at Gen2ToGen1LinkComms and CheckTimeCapsuleCompatibility. Start sessions with explicit game and language selection until traces establish what can be identified reliably.

## Local development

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
directions, and exchanges mail through the native Gen II mail routine for
the nine Gold, Silver and Crystal pairs. It records 84 CSV traces under
`local/emulator/traces/`, using fixed clock roles and synthetic buffers.

The stock menu check boots any two supported ROMs, seeds a valid
save, party and clock role for each, then enters the Trade Center or Time
Capsule exchange.
It sends joypad input through one cancellation and two consecutive trades,
compares the working parties with SRAM, and reloads each battery save in a
fresh emulator through the ROM's checksum-validated load routine. For Time
Capsule pairs the probe stops after the second save, at the entry to the
next exchange, so both ROMs prove they completed the save. Logs and
serial traces go under `local/emulator/menus/`.

```sh
bin/verify_emulator_trade ./local/emulator/sameboy_probe \
  silver local/build/pokegold gold local/build/pokegold
bin/verify_emulator_trade --reception ./local/emulator/sameboy_probe \
  silver local/build/pokegold crystal ../../pret/pokecrystal
```

With `--reception`, the probe starts with an unconnected serial state and
staggers arrivals. It runs the ROM routines for connection and room agreement
before entering the console trade. The harness seeds the initial save and
steps past map navigation after the room selection. Add `--delay-frames 120`
to delay the second game's first offer by 120 emulated frames while the first
game waits.

See [MILESTONES.md](MILESTONES.md) for coverage and outstanding checks.

### Replay an emulator peer in the portal

Open a session in the portal and attach a matching capture using its numeric
ID from the URL. For example, use a Silver-versus-Silver session with the
following trace prefix.

```sh
bin/replay_emulator_peer SESSION_ID local/emulator/traces/silver-silver
```

Reload the session to see the decoded peer party. Stage and confirm an offer,
then choose **Complete replay trade** to record its receipt. Canceling an
offer keeps the captured peer available. Completing one consumes the snapshot
so a second trade requires a fresh capture. Replay reads the random, party
and patch traces and retains mail when the matching mail trace is present.
Older captures use an empty mail frame. Completion is a browser action. This workflow leaves live cable confirmation and cartridge saving
for the full transport. Time Capsule captures carry Gen I records from both
endpoints. The portal displays the captured wire records and converts a
received record to Gen II when the active team uses that format.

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
only if the session revision still matches. For mixed-generation pairings
the runner converts the Gen II team to the Gen I wire format before exchange.
It uses the ROM serial routines
with a supplied peer team and leaves the menus and save routines out of the
exchange.

### Control a linked emulator from the portal

Start the portal and open a session for the desired game pairing. Choose a
saved peer team for the handheld game. Start the live runner with both IDs.

```sh
bin/live_emulator_peer SESSION_ID PEER_TEAM_ID ./local/emulator/sameboy_probe \
  local/build/pokered local/build/pokegold ../../pret/pokecrystal
```

Reload once the runner prints that the emulator is ready. Stage an offer from
either party, then confirm or cancel it in the browser. The runner pauses both
ROMs at their menu boundaries while it waits for browser input. The portal
records the receipt after the stock games save and return to the party menu.
It uses both saved parties for the next trade. When an evolution needs a move
slot, choose a replacement or skip the move in the browser. HM moves are
protected by the game. End the session from the party menu to exchange the
room-exit action, stop the runner and archive the final party.

The optional Chromium integration drives this path with the actual compiled
probe. Set `LIVE_PROBE`, `LIVE_POKERED`, `LIVE_POKEGOLD` and
`LIVE_POKECRYSTAL` to absolute paths and run `BROWSER_SPECS=1 bundle exec rspec`.

## Protocol and hardware experiments

See [MILESTONES.md](MILESTONES.md) for verification results and outstanding work. The following procedures cover protocol and hardware experiments.

1. Use two linked emulator instances and the local symbols to record known-good exchanges. Include refusal, delayed selection, two consecutive trades and exit. Compare against real cable captures before setting timing limits.
2. Try Pi 4 alone first. Use a level-translated breakout and logic analyzer. Measure clock negotiation, shortest inter-byte gap and response deadlines for each mode. Prototype a standalone C transport with preloaded replies. Stress it during web requests, Wi-Fi activity and SQLite writes. Require matching traces, no missed edges or timeouts and repeatable consecutive trades before accepting it. If scheduling jitter breaks timing, move clock and byte handling to the available Pico over USB and retain the same host interface.
3. Replay the captures against a deterministic protocol implementation. Separate byte transport from game state. Test malformed parties, disconnects during confirmation and repeated completion events.
4. Run Sinatra and SQLite on the Pi 4. One process owns the cable. Freeze the trainer and party at exchange time. The portal selects a slot from that snapshot and confirms or cancels against the current offer. Reject stale browser commands. Keep browser, database and optional e-ink refreshes outside serial deadlines.
5. Journal both offers before final confirmation. Commit each completed swap and party revision together, keyed by session and trade number. A final sync precedes the cartridge save, so a dropped link there can leave an uncertain outcome. Preserve both snapshots for reconciliation. Never blindly replay a swap after reboot.
6. Show session history and box contents after disconnect. Keep original trainer name and ID independent of current ownership.

## Hardware references

- [Raspberry Pi GPIO specifications](https://www.raspberrypi.com/documentation/computers/raspberry-pi.html) and [GB-Link wiring notes](https://github.com/GB-Link/gblink-pro) cover the 3.3 V and 5 V boundary. Verify the breakout schematic, cable continuity and signal levels before connecting GPIO. Use suitable level translation for data and clock, share ground and keep power rails separate.
- [Pico trading demonstration](https://www.tomshardware.com/news/raspberry-pi-pico-gameboy-cable-sniffer-emulates-pokemon-trading) provides a Gen I precedent. A USB microcontroller could buffer the party and handle timing locally. Measure worst-case response latency under load if using Linux GPIO directly.
- [Pokémon GB Online Trades](https://github.com/Lorenzooone/PokemonGB_Online_Trades) offers a comparison implementation for link behavior. Check licensing before reusing code.

## First physical bench

Available equipment includes a Game Boy Color, Pokémon Silver (English), GBC link cable, [vaguilar six-pin breakout](https://www.tindie.com/products/vaguilar/gameboy-coloradvancesp-link-cable-breakout-board/), Pi 4, spare Pico, breadboard, jumper wires and multimeter. A level shifter is planned. The [GB-Link project](https://github.com/GB-Link/gblink-pro) suggests SparkFun BOB-12009 for a similar setup. Verify signal timing on this bench.

The [Amazon module under consideration](https://www.amazon.com/dp/B0F9NCV286) was described as a presoldered four-channel bidirectional converter. Its exact circuit and purchase status are unconfirmed. Check the actual board for 3.3 V and 5 V support and verify its pinout. Reserve three channels for data in, data out and clock. A logic analyzer is optional and has not been confirmed available.

The breakout seller specifies aligning the two board dots with the two connector bumps. The listing describes a PCB and headers and documents no level shifting. Treat it as passive.

1. With the cable disconnected from powered devices, check continuity from the handheld plug to each header. Account for [connector mirroring and crossed data lines](https://badd10de.dev/notes/gb-link-cables.html). Label the paths by signal direction at the handheld. Leave VCC and unused pins disconnected.
2. Verify 5 V to 3.3 V translation on handheld output, 3.3 V to 5 V on handheld input, and direction control for the shared clock. Start with Pi drivers disabled. Confirm levels and clock ownership before driving signals.
3. Use pokegold/roms.sha1 to verify a local pokesilver.gbc build for reference traces. Start with Silver in Trade Center against simulated Gold, Silver and Crystal. Repeat in Time Capsule against simulated Red and Blue once unlocked. Include a canceled offer and two completed swaps per pairing.
4. These five tests cover Silver as the physical endpoint. Keep native Gen I and reverse Time Capsule hardware coverage marked unverified until a matching cartridge is available. Exercise the full matrix in emulation.

Later hardware phase — add Crystal for its version-specific behavior and either Red or Blue for native Gen I and reverse Time Capsule testing. No additional cartridges are needed for initial Silver testing.
