# Milestones

| Milestone | Status |
|---|---|
| Local catalogs and record codecs | Implemented. All five ROM digests and selected tables verified. |
| Derived stats, shiny presets and Time Capsule | Implemented. SameBoy routine checks pass in both conversion directions for Gold, Silver and Crystal. |
| Party, patch, action and mail framing | Implemented and covered by RSpec. Native ROM preparation buffers match for all five games. |
| SQLite session journal and browser workflows | Implemented for simulation. Chromium verifies cancellation, two consecutive trades, original trainer identity, reusable teams and reconciliation. |
| Emulator serial buffers | All 25 ordered game pairs pass isolated transfers, including mail for the nine native Gen II pairs. Native and Time Capsule captures drive portal replay offers and receipts. |
| Stock cartridge trade menus | All 25 ordered pairs passed one cancellation, two consecutive trades and save reloads through the ROM load routines. Coverage includes Red, Blue and Time Capsule. The harness seeds parties directly. In a separate run, all nine native Gen II pairs negotiated clock roles and checked room agreement through the stock reception routines before trading. |
| Live portal transport | The portal drives stock menus through a live SameBoy runner for native Gen I, native Gen II and Time Capsule. Chromium verified a cancellation, two consecutive Silver trades and save-backed receipts. Red/Blue and mixed-generation cases passed the same journal workflow. Physical transport remains pending. |
| Wi-Fi client and access point | Portal controls and rollback logic implemented. NetworkManager command behavior is covered by a test double. Live deployment is pending. |
| Appliance service | systemd unit and production Puma configuration verified on the development host. Pi provisioning and reboot checks are pending. |
| Pi/Pico link transport | Pending first cable connection, timing and load measurements. |

The first cartridge demonstration should cancel an offer, complete two trades
without leaving the room, then restart the appliance and verify the final party
and receipts. The browser suite exercises the same scenario with an
explicitly simulated peer.

## Verification status

- RSpec covers record layouts, text padding, stats, Time Capsule restrictions,
  exchange framing, journal recovery, trade evolution and NetworkManager
  checkpoint handling. Chromium exercises portal workflows and produces
  screenshots using a synthetic peer.
- The Red, Blue, Gold and Silver ROMs were built in ignored copies of the
  checkouts. Those four builds and the existing Crystal ROM matched their
  respective `roms.sha1` entries. Catalog verification compares species names,
  move IDs/power/PP, and the leading base-stat data to matching ROM symbols.
- The SameBoy routine probe compares native party and patch buffers for Red,
  Blue, Gold, Silver and Crystal, native mail buffers for Gen II, and outbound
  party data plus inverse record conversion for Gold, Silver and Crystal
  Time Capsule. These checks start with synthetic WRAM and exercise specific
  cartridge routines. The stock menu check starts at the console exchange
  with preselected clock roles and uses joypad input for all offers and
  confirmations.
- All 25 ordered pairs passed isolated linked-emulator transfers of the
  random, party and patch buffers. The harness connects two emulated Game
  Boys at the serial bit callbacks and enters the ROM serial routines
  directly. It fixes the handheld as clock owner for the trace. Native
  mail preparation is covered by the single-ROM probe. Gold, Silver and
  Crystal have separate stock menu and SRAM checks. The Silver browser
  workflow replays captured random, party and patch streams, then checks
  that the resulting receipt preserves the decoded record and OT fields.
  Two consecutive Silver exchanges also verified that the updated portal
  party was transmitted on the second pass and both receipts persisted.
- Physical exchanges, physical clock negotiation and Linux GPIO timing are unverified
  for all 25 ordered game pairs. Start with the five Silver bench cases below.

