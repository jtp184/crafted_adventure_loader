require_relative "support/browser"

RSpec.describe "Trading portal", type: :feature, browser: true do
  include BrowserSupport
  include Capybara::DSL
  include Capybara::RSpecMatchers

  before do
    setup_portal
    Capybara.current_driver = :crafted_chromium
  end

  after do
    page.driver.quit
    FileUtils.remove_entry(@workspace)
  end

  it "builds a team, cancels an offer, trades twice and saves the final party" do
    visit "/"
    expect(page).to have_text("Create a trainer and a team")
    fill_in "Name", with: "RED", exact: true
    fill_in "Trainer ID", with: "101"
    select "Classic", from: "Portal sprite"
    click_button "Save trainer"
    expect(page).to have_text("RED · ID 101")

    click_link "Silver", exact: true
    select "Charmander", from: "Species"
    fill_in "Level", with: "12", exact: true
    fill_in "Original trainer ID", with: "101"
    select "On", from: "Shiny DV preset"
    click_button "Fill defaults"
    expect(page).to have_field("Fields JSON", with: /"dvs":\s*\[\s*10,\s*10,\s*10,\s*10/m)
    fill_in "Original trainer name", with: "RED"
    fill_in "Nickname", with: "EMBER"
    click_button "Encode Pokémon"
    expect(page).to have_button("Add to team draft", disabled: false)
    capture("01-pokemon-builder")

    fill_in "Nickname", with: "BLAZE"
    expect(page).to have_button("Add to team draft", disabled: true)
    expect(page).to have_field("Party member JSON", with: "")
    fill_in "Nickname", with: "EMBER"
    click_button "Encode Pokémon"
    expect(page).to have_button("Add to team draft", disabled: false)
    click_button "Add to team draft"
    expect(page).to have_text("1 of 6 slots used")
    click_link "Return to teams"

    draft = JSON.parse(find_field("Party JSON").value)
    draft += [member(7, "SHELL", ot: "RED"), member(1, "FERN", ot: "RED")]
    fill_in "Party JSON", with: JSON.generate(draft)
    fill_in "Team name", with: "Route One"
    click_button "Save team"
    expect(page).to have_select("Team", with_options: ["Route One · Silver"])
    select "Crystal", from: "Handheld game"
    click_button "Open session"

    stage("SPARK", 25, slot: 2)
    within(".offer") do
      expect(page).to have_text("SQUIRTLE")
      expect(page).to have_text("PIKACHU")
    end
    expect(page).to have_css(".tile-outgoing", text: "SHELL")
    expect(page).to have_no_css("h2", text: "Trade history")
    controls_bottom = find(".trade-controls").evaluate_script("this.getBoundingClientRect().bottom")
    party_top = all(".party-grid").first.evaluate_script("this.getBoundingClientRect().top")
    expect(party_top).to be > controls_bottom
    capture("02-trade-offer", size: [1120, 1390])
    click_button "Cancel offer"
    expect(page).to have_button("Stage offer")
    expect(page).to have_text("SHELL")

    stage("SPARK", 25, slot: 2)
    click_button "Confirm offer"
    click_button "Simulate completion"
    expect(page).to have_no_text("SHELL")
    within("section", text: "Your party") { expect(page.all("li").last).to have_text("SPARK") }

    stage("PUFF", 39, slot: 3)
    click_button "Confirm offer"
    click_button "Simulate completion"
    expect(page).to have_button("Stage offer")
    click_button "End session"
    within("section", text: "Your party") do
      expect(page).to have_text("PUFF")
      expect(page).to have_no_text("SPARK")
    end
    capture("03-completed-trades")
    fill_in "Final team name", with: "After Cable Club"
    click_button "Save as team"
    expect(page).to have_select("Team", with_options: ["Route One · Silver", "After Cable Club · Silver"])

    within("form[action='/teams/from-collection']") do
      tile = find("label", text: "JIGGLYPUFF")
      expect(tile).to have_text("PUFF · Lv. 12")
      expect(tile).to have_no_text("OT BLUE")
      tile.click
      expect(tile.find("input")).to be_checked
      fill_in "Team name", with: "Collection Pick"
      click_button "Save selected Pokémon as team"
    end
    expect(page).to have_select("Team", with_options: ["Collection Pick · Silver"])
    capture("04-collection")
  end

  it "reconciles a disconnected confirmation after reopening the persistent session" do
    store = CraftedAdventureLoader::TradeStore.new(@database_path)
    trainer = store.save_trainer(name: "RED", trainer_id: 101, sprite: "classic")
    team = store.save_team(name: "Route One", game: "silver", party: [member(4, "EMBER", ot: "RED")])
    id = store.start_session(trainer_id: trainer, team_id: team, remote_game: "crystal")
    store.close

    visit "/sessions/#{id}"
    stage("SPARK", 25, slot: 1)
    click_button "Confirm offer"
    expect(page).to have_button("Simulate completion")
    click_button "End session"
    expect(page).to have_button("Trade completed")
    page.driver.browser.manage.window.resize_to(430, 950)
    expect(page.evaluate_script("document.documentElement.scrollWidth"))
      .to eq(page.evaluate_script("document.documentElement.clientWidth"))
    expect(find_button("Trade completed").evaluate_script("this.getBoundingClientRect().bottom"))
      .to be < page.evaluate_script("window.innerHeight")
    capture("05-mobile-reconciliation")
    click_button "Trade completed"
    expect(page).to have_text("Closed")
    within("section", text: "Your party") { expect(page).to have_text("SPARK") }
  end
  it "trades a Pokémon from a captured emulator exchange outside simulation mode" do
    loader = CraftedAdventureLoader
    Capybara.app.set :simulation, false
    store = loader::TradeStore.new(@database_path)
    trainer = store.save_trainer(name: "RED", trainer_id: 101, sprite: "classic")
    team = store.save_team(name: "Route One", game: "silver", party: [member(4, "EMBER", ot: "RED")])
    id = store.start_session(trainer_id: trainer, team_id: team, remote_game: "silver")
    mode = loader::LinkMode.new(handheld: :silver, appliance: :silver)
    prefix = ENV["SILVER_REPLAY_TRACE"]
    unless prefix
      prefix = File.join(@workspace, "silver-synthetic")
      entry = member(25, "SPARK")
      wire_member = loader::PartyPacket::Member.new(
        species: 25, **entry.transform_values { |value| [value].pack("H*") }
      )
      wire_party = loader::PartyPacket::Party.new(
        trainer_name: wire_member.ot, trainer_id: 202, members: [wire_member]
      )
      frame = loader::LinkExchange.new(mode).encode(wire_party, random: (1..10).to_a.pack("C*"))
      %w[random party patches].each do |phase|
        CSV.open("#{prefix}-#{phase}.csv", "w") do |csv|
          csv << %w[ticks clock outgoing incoming]
          ("\xfd\xfd".b + frame.public_send(phase)).bytes.each_with_index do |byte, index|
            csv << [index * 100, 1, "%02x" % byte, "%02x" % byte]
          end
        end
      end
    end
    peer = loader::FrameReplay.new(mode).peer(
      random: "#{prefix}-random.csv", party: "#{prefix}-party.csv", patches: "#{prefix}-patches.csv"
    )
    store.attach_replay_peer(id, revision: 0, peer: peer)

    visit "/sessions/#{id}"
    expect(page).to have_text("Emulator capture replay")
    expect(page).to have_no_field("Peer party JSON")
    click_button "Stage offer"
    click_button "Cancel offer"
    expect(page).to have_button("Stage offer")
    click_button "Stage offer"
    expect(page).to have_button("Confirm offer")
    capture("06-emulator-capture-replay", size: [1120, 1390]) if ENV["SILVER_REPLAY_TRACE"]
    click_button "Confirm offer"
    click_button "Complete replay trade"
    expect(page).to have_text("Waiting for a peer offer.")
    expect(page).to have_no_button("Stage offer")
    expect(store.session(id).fetch(:party)).to eq([peer.fetch(:members).first])
    expect(store.history(id).first.fetch(:pokemon)).to eq(peer.fetch(:members).first)
  ensure
    store&.close
  end

  it "drives two saved ROM trades and a cancellation through the browser" do
    probe, red, gold, crystal = ENV.values_at("LIVE_PROBE", "LIVE_POKERED", "LIVE_POKEGOLD", "LIVE_POKECRYSTAL")
    skip "Set LIVE_PROBE and the three LIVE_POKE checkout paths to run stock menu integration" unless probe && red && gold && crystal

    loader = CraftedAdventureLoader
    Capybara.app.set :simulation, false
    store = loader::TradeStore.new(@database_path)
    trainer = store.save_trainer(name: "RED", trainer_id: 101, sprite: "classic")
    catalog = JSON.parse(File.read(File.join(@catalog_dir, "silver.json")), symbolize_names: true)
    builder = loader::PartyBuilder.new(catalog)
    fixture = ->(species, nickname, ot, level: 12, moves: nil) do
      fields = builder.defaults(species: species, level: level, trainer_id: species)
      fields[:moves] = moves if moves
      builder.member(fields, ot: ot, nickname: nickname)
    end
    local_party = [fixture.call(4, "EMBER", "RED"), fixture.call(1, "FERN", "RED")]
    remote_party = [
      fixture.call(7, "SHELL", "BLUE"),
      fixture.call(64, "MIND", "BLUE", level: 21, moves: [15, 45, 39, 98])
    ]
    team = store.save_team(name: "Route One", game: "silver", party: local_party)
    peer_team = store.save_team(name: "Remote", game: "silver", party: remote_party)
    id = store.start_session(trainer_id: trainer, team_id: team, remote_game: "silver")
    url = "/sessions/#{id}"
    visit url

    log = File.join(@workspace, "live-probe.log")
    runner = Process.spawn({ "CRAFTED_ADVENTURE_DB" => @database_path, "CRAFTED_ADVENTURE_CATALOGS" => @catalog_dir },
                           File.join(BrowserSupport::ROOT, "bin/live_emulator_peer"), id.to_s, peer_team.to_s,
                           probe, red, gold, crystal, out: log, err: [:child, :out], pgroup: true)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
    until store.session(id)[:live_peer]
      raise "Probe did not attach: #{File.read(log)}" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.1
    end
    visit url
    expect(page).to have_text("Linked emulator")
    expect(page).to have_no_field("Peer party JSON")
    find_field("Your slot").find("option[value='1']").select_option
    click_button "Stage offer"
    click_button "Cancel offer"
    expect(page).to have_button("Stage offer", wait: 60)
    expect(store.history(id)).to be_empty

    find_field("Peer slot").find("option[value='1']").select_option
    click_button "Stage offer"
    click_button "Confirm offer"
    expect(page).to have_button("Save move choice", wait: 90)
    expect(page).to have_text("PSYBEAM")
    expect(find_field("Move to replace")).to have_no_css("option[value='0']")
    find_field("Move to replace").find("option[value='1']").select_option
    click_button "Save move choice"
    expect(page).to have_button("Stage offer", wait: 90)
    expect(store.history(id).map { |entry| entry[:pokemon][:nickname] }).to eq([remote_party.last[:nickname]])

    click_button "Stage offer"
    click_button "Confirm offer"
    expect(page).to have_button("Stage offer", wait: 90)
    click_button "End session"
    expect(page).to have_button("Save as team")
    _, status = Process.wait2(runner)
    runner = nil
    expect(status).to be_success, File.read(log)
    final_party = store.session(id).fetch(:party)
    expect(final_party.map { |member| member[:nickname] }).to eq(remote_party.reverse.map { |member| member[:nickname] })
    evolved = loader::RecordCodec.new(game: :silver, kind: :party).decode([final_party.first.fetch(:record)].pack("H*"))
    expect(evolved.values_at(:species, :moves)).to eq([65, [15, 60, 39, 98]])
    expect(store.history(id).map { |entry| entry[:pokemon][:ot] }).to eq([remote_party.last[:ot], remote_party.first[:ot]])
  ensure
    if runner
      Process.kill("TERM", -runner)
      Process.wait(runner)
    end
    store&.close
  end

  it "keeps a move replacement choice in the evolved working party" do
    loader = CraftedAdventureLoader
    catalog_path = File.join(@catalog_dir, "silver.json")
    catalog = JSON.parse(File.read(catalog_path), symbolize_names: true)
    catalog[:pokemon].find { |mon| mon.fetch(:id) == 25 }[:evolution_table] = "FixtureTradeEvolution"
    catalog[:evolutions_and_moves][:FixtureTradeEvolution] = { evolutions: [%w[EVOLVE_TRADE -1 JIGGLYPUFF]] }
    catalog[:evolutions_and_moves][:NoEvolution][:learnset] = [[12, "SING"]]
    catalog[:item_ids][:EVERSTONE] = 112
    catalog[:moves] = [{ id: 47, symbol: "SING", name: "SING", pp: 15 }]
    File.write(catalog_path, JSON.generate(catalog))
    store = loader::TradeStore.new(@database_path)
    trainer = store.save_trainer(name: "RED", trainer_id: 101, sprite: "classic")
    team = store.save_team(name: "Route One", game: "silver", party: [member(4, "EMBER", ot: "RED")])
    id = store.start_session(trainer_id: trainer, team_id: team, remote_game: "silver")

    codec = loader::RecordCodec.new(game: :silver, kind: :party)
    incoming = member(25, "SPARK")
    fields = codec.decode([incoming.fetch(:record)].pack("H*")).merge(moves: [1, 2, 3, 4])
    incoming[:record] = codec.encode(fields).unpack1("H*")
    store.propose(id, revision: 0, outgoing_slot: 0, peer_slot: 0, peer_party: [incoming])

    visit "/sessions/#{id}"
    click_button "Confirm offer"
    click_button "Simulate completion"
    expect(page).to have_text("can learn SING")
    expect(page).to have_no_button("Stage offer")
    select "Move 3", from: "Move to replace"
    click_button "Save move choice"
    expect(page).to have_button("Stage offer")

    result = store.session(id).fetch(:party).first
    updated = codec.decode([result.fetch(:record)].pack("H*"))
    expect(updated.fetch(:moves)).to eq([1, 2, 47, 4])
    expect(updated.fetch(:pp)[2]).to eq(remaining: 15, ups: 0)
    expect(result).not_to have_key(:pending_moves)
    expect(store.history(id).first.fetch(:pokemon)).to eq(incoming)
  ensure
    store&.close
  end

end
