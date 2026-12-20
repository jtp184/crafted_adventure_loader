require_relative "../lib/crafted_adventure_loader"

RSpec.describe CraftedAdventureLoader::TradeEvolution do
  it "trade item and everstone" do
    catalog = {
      game: :crystal, charmap: [],
      item_ids: { "EVERSTONE" => 112, "METAL_COAT" => 143 },
      species: [{ id: 95, name: "ONIX" }, { id: 208, name: "STEELIX" }],
      pokemon: [
        { id: 95, symbol: "ONIX", evolution_table: "OnixEvosAttacks" },
        { id: 208, symbol: "STEELIX", base_stats: { hp: 75, attack: 85 },
          evolution_table: "SteelixEvosAttacks" }
      ],
      moves: [
        { id: 21, symbol: "SLAM", name: "SLAM", pp: 20 },
        { id: 103, symbol: "SCREECH", name: "SCREECH", pp: 40 }
      ],
      evolutions_and_moves: {
        "OnixEvosAttacks" => { evolutions: [%w[EVOLVE_TRADE METAL_COAT STEELIX]] },
        "SteelixEvosAttacks" => { learnset: [[50, "SLAM"], [50, "SCREECH"]] }
      }
    }
    effect = CraftedAdventureLoader::TradeEvolution.new(catalog)
    codec = CraftedAdventureLoader::RecordCodec.new(game: :crystal, kind: :party)
    fields = codec.decode("\0" * 48).merge(species: 95, item: 143, level: 50, hp: 80, max_hp: 95, moves: [1, 2, 3, 0])
    member = { species: 95, record: codec.encode(fields).unpack1("H*"), ot: "50" * 11, nickname: "50" * 11 }
    expect(effect.apply(member, room: "time_capsule")).to eq(member)

    evolved = effect.apply(member, room: "trade_center")
    expect(evolved.fetch(:species)).to eq(208)
    expect(evolved.fetch(:pre_evolution_record)).to eq(member.fetch(:record))
    expect(evolved.fetch(:ot)).to eq(member.fetch(:ot))
    result = codec.decode([evolved.fetch(:record)].pack("H*"))
    expect(result.values_at(:species, :item, :max_hp, :hp)).to eq([208, 0, 135, 120])
    expect(result[:moves]).to eq([1, 2, 3, 21])
    expect(result[:pp].last).to eq(remaining: 20, ups: 0)
    expect(evolved.fetch(:pending_moves)).to eq([{ id: 103, name: "SCREECH", pp: 40 }])

    blocked = member.merge(record: codec.encode(fields.merge(item: 112)).unpack1("H*"))
    expect(effect.apply(blocked, room: "trade_center")).to eq(blocked)
  end
end
