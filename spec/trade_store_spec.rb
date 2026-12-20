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
