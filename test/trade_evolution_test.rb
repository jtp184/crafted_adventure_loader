require "minitest/autorun"
require_relative "../lib/crafted_adventure_loader"

class TradeEvolutionTest < Minitest::Test
  Loader = CraftedAdventureLoader
  def test_trade_item_and_everstone
    catalog = {
      game: :crystal, charmap: [],
      item_ids: { "EVERSTONE" => 112, "METAL_COAT" => 143 },
      species: [{ id: 95, name: "ONIX" }, { id: 208, name: "STEELIX" }],
      pokemon: [
        { id: 95, symbol: "ONIX", evolution_table: "OnixEvosAttacks" },
        { id: 208, symbol: "STEELIX", base_stats: { hp: 75, attack: 85 } }
      ],
      evolutions_and_moves: { "OnixEvosAttacks" => { evolutions: [%w[EVOLVE_TRADE METAL_COAT STEELIX]] } }
    }
    effect = Loader::TradeEvolution.new(catalog)
    codec = Loader::RecordCodec.new(game: :crystal, kind: :party)
    fields = codec.decode("\0" * 48).merge(species: 95, item: 143, level: 50, hp: 80, max_hp: 95)
    member = { record: codec.encode(fields).unpack1("H*"), ot: "50" * 11, nickname: "50" * 11 }
    assert_equal member, effect.apply(member, room: "time_capsule")

    evolved = effect.apply(member, room: "trade_center")
    assert_equal member.fetch(:record), evolved.fetch(:pre_evolution_record)
    assert_equal member.fetch(:ot), evolved.fetch(:ot)
    result = codec.decode([evolved.fetch(:record)].pack("H*"))
    assert_equal [208, 0, 135, 120], result.values_at(:species, :item, :max_hp, :hp)

    blocked = member.merge(record: codec.encode(fields.merge(item: 112)).unpack1("H*"))
    assert_equal blocked, effect.apply(blocked, room: "trade_center")
  end
end
