require "minitest/autorun"
require "tmpdir"
require_relative "../lib/crafted_adventure_loader"
require_relative "../lib/crafted_adventure_loader/trade_store"

class TradeStoreTest < Minitest::Test
  Loader = CraftedAdventureLoader

  def setup
    @directory = Dir.mktmpdir
    @path = File.join(@directory, "test.sqlite3")
    @store = Loader::TradeStore.new(@path)
    @trainer = @store.save_trainer(name: "ASH", trainer_id: 100, sprite: "trainer")
    @original = [member(1), member(2), member(3)]
    @team = @store.save_team(name: "Starter", game: "silver", party: @original)
    @id = @store.start_session(trainer_id: @trainer, team_id: @team, remote_game: "crystal")
  end

  def teardown
    @store.close
    FileUtils.remove_entry(@directory)
  end

  def test_cancel_two_trades_and_restart
    incoming, second = member(4), member(5)
    replay = Loader::Replay.new(@store, @id)
    states = replay.run([
      offer(0, incoming), { event: :cancel, revision: 1 },
      offer(2, incoming), { event: :confirm, revision: 3 },
      { event: :complete, trade_number: 1 }, { event: :complete, trade_number: 1 },
      offer(5, second, 2), { event: :confirm, revision: 6 },
      { event: :complete, trade_number: 2 }, { event: :disconnect, revision: 8 }
    ])
    assert_equal @original, states[1][:party]
    assert_equal [@original[0], @original[2], incoming], states[4][:party]
    assert_equal states[4], states[5]
    restart
    assert_equal [@original[0], @original[2], second], @store.session(@id)[:party]
    assert_equal [incoming, second], @store.history(@id).map { |entry| entry[:pokemon] }
    assert_equal @original, @store.teams.first[:party]
    @store.save_final_team(@id, name: "Final")
    assert_equal ["Starter", "Final"], @store.teams.map { |team| team[:name] }
  end

  def test_confirmed_offer_requires_reconciliation_after_restart
    replay = Loader::Replay.new(@store, @id)
    replay.run([offer(0, member(4)), { event: :confirm, revision: 1 }])
    assert_raises(Loader::TradeStore::Conflict) { @store.cancel(@id, revision: 1) }
    restart
    state = @store.session(@id)
    assert_equal "uncertain", state[:phase]
    assert_empty @store.history(@id)
    result = @store.resolve(@id, revision: state[:revision], completed: true)
    assert_equal "closed", result[:phase]
    assert_equal 1, @store.history(@id).length
    assert_equal result[:party], @store.collection.map { |entry| entry[:pokemon] }
  end

  private

  def restart
    @store.close
    @store = Loader::TradeStore.new(@path)
    @store.recover!
  end

  def member(species)
    { record: "%02x" % species + "00" * 47, ot: "50" * 11, nickname: "50" * 11 }
  end

  def offer(revision, incoming, slot = 1)
    { event: :offer, revision: revision, outgoing_slot: slot, peer_slot: 0, peer_party: [incoming] }
  end
end
