require "tmpdir"
require_relative "../lib/crafted_adventure_loader"
require_relative "../lib/crafted_adventure_loader/trade_store"

RSpec.describe CraftedAdventureLoader::TradeStore do

  before do
    @directory = Dir.mktmpdir
    @path = File.join(@directory, "test.sqlite3")
    @store = CraftedAdventureLoader::TradeStore.new(@path)
    @trainer = @store.save_trainer(name: "ASH", trainer_id: 100, sprite: "trainer")
    @original = [member(1), member(2), member(3)]
    @team = @store.save_team(name: "Starter", game: "silver", party: @original)
    @id = @store.start_session(trainer_id: @trainer, team_id: @team, remote_game: "crystal")
  end

  after do
    @store.close
    FileUtils.remove_entry(@directory)
  end

  it "cancel two trades and restart" do
    incoming, second = member(4), member(5)
    replay = CraftedAdventureLoader::Replay.new(@store, @id)
    states = replay.run([
      offer(0, incoming), { event: :cancel, revision: 1 },
      offer(2, incoming), { event: :confirm, revision: 3 },
      { event: :complete, trade_number: 1 }, { event: :complete, trade_number: 1 },
      offer(5, second, 2), { event: :confirm, revision: 6 },
      { event: :complete, trade_number: 2 }, { event: :disconnect, revision: 8 }
    ])
    expect(states[1][:party]).to eq(@original)
    expect(states[4][:party]).to eq([@original[0], @original[2], incoming])
    expect(states[5]).to eq(states[4])
    restart
    expect(@store.session(@id)[:party]).to eq([@original[0], @original[2], second])
    expect(@store.history(@id).map { |entry| entry[:pokemon] }).to eq([incoming, second])
    expect(@store.teams.first[:party]).to eq(@original)
    @store.save_final_team(@id, name: "Final")
    expect(@store.teams.map { |team| team[:name] }).to eq(["Starter", "Final"])
  end

  it "confirmed offer requires reconciliation after restart" do
    replay = CraftedAdventureLoader::Replay.new(@store, @id)
    replay.run([offer(0, member(4)), { event: :confirm, revision: 1 }])
    expect { @store.cancel(@id, revision: 1) }.to raise_error(CraftedAdventureLoader::TradeStore::Conflict)
    restart
    state = @store.session(@id)
    expect(state[:phase]).to eq("uncertain")
    expect(@store.history(@id)).to be_empty
    result = @store.resolve(@id, revision: state[:revision], completed: true)
    expect(result[:phase]).to eq("closed")
    expect(@store.history(@id).length).to eq(1)
    expect(@store.collection.map { |entry| entry[:pokemon] }).to eq(result[:party])
  end

  it "keeps the roster species in the destination game's numbering after Time Capsule trades" do
    gen1 = { game: :red, pokemon: [{ id: 153, dex_number: 1 }] }
    gen2 = {
      game: :silver, pokemon: [{
        id: 1, dex_number: 1, gen1_id: 153, types: [22, 3], gen1_special: 65,
        base_stats: { special_attack: 65, special_defense: 65 }
      }],
      mail_items: [], catch_rate_items: {}
    }
    @store.close
    catalogs = { "red" => gen1, "silver" => gen2 }
    @store = CraftedAdventureLoader::TradeStore.new(@path, catalog: catalogs.method(:fetch))
    red_member = member(153).merge(record: "99" + "00" * 43, species: 153)
    silver_member = member(1).merge(species: 1)
    red_team = @store.save_team(name: "Kanto", game: "red", party: [red_member])

    [[red_team, "silver", silver_member, 153], [@team, "red", red_member, 1]].each do |team, remote, peer, species|
      id = @store.start_session(trainer_id: @trainer, team_id: team, remote_game: remote)
      result = @store.propose(id, revision: 0, outgoing_slot: 0, peer_slot: 0, peer_party: [peer])
      expect(result.fetch(:incoming)).to include(species: species, original_record: peer.fetch(:record))
      @store.confirm(id, revision: 1)
      completed = @store.complete(id, trade_number: 1)
      expect(completed.fetch(:party).last.fetch(:species)).to eq(species)
      expect(@store.history(id).first.fetch(:pokemon).fetch(:species)).to eq(species)
    end

    captured = @store.start_session(trainer_id: @trainer, team_id: red_team, remote_game: "silver")
    @store.attach_replay_peer(captured, revision: 0, peer: { game: "red", members: [red_member] })
    staged = @store.propose(captured, revision: 1, outgoing_slot: 0, peer_slot: 0)
    expect(staged.fetch(:incoming)).to eq(red_member)
    @store.confirm(captured, revision: 2)
    expect(@store.complete(captured, trade_number: 1, replay_only: true).fetch(:party)).to eq([red_member])
  end

  it "waits for live cancellation and reconciles a confirmation if the emulator disappears" do
    peer = [member(4)]
    @store.attach_live_peer(@id, revision: 0, token: "probe", peer: peer)
    @store.propose(@id, revision: 1, outgoing_slot: 0, peer_slot: 0, live: true)
    expect(@store.cancel(@id, revision: 2).fetch(:phase)).to eq("canceling")
    expect { @store.propose(@id, revision: 3, outgoing_slot: 0, peer_slot: 0, live: true) }
      .to raise_error(described_class::Conflict)
    @store.finish_live_cancellation(@id, revision: 3, token: "probe")
    @store.propose(@id, revision: 4, outgoing_slot: 0, peer_slot: 0, live: true)
    @store.confirm(@id, revision: 5)
    expect { @store.complete(@id, trade_number: 1) }.to raise_error(described_class::Conflict)

    restart
    state = @store.session(@id)
    expect(state.fetch(:phase)).to eq("uncertain")
    expect(state).not_to have_key(:live_token)
    expect(@store.history(@id)).to be_empty
    expect(@store.resolve(@id, revision: state.fetch(:revision), completed: false).fetch(:party)).to eq(@original)
  end

  def restart
    @store.close
    @store = CraftedAdventureLoader::TradeStore.new(@path)
    @store.recover!
  end

  def member(species)
    { record: "%02x" % species + "00" * 47, ot: "50" * 11, nickname: "50" * 11 }
  end

  def offer(revision, incoming, slot = 1)
    { event: :offer, revision: revision, outgoing_slot: slot, peer_slot: 0, peer_party: [incoming] }
  end
end
