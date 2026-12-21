require_relative "../lib/crafted_adventure_loader"

RSpec.describe CraftedAdventureLoader::TimeCapsule do

  before do
    gen1 = {
      game: :red, pokemon: [{ id: 153, dex_number: 1 }]
    }
    gen2 = {
      game: :crystal, pokemon: [{
        id: 1, dex_number: 1, gen1_id: 153, types: [22, 3], gen1_special: 65,
        base_stats: { special_attack: 65, special_defense: 80 }
      }],
      mail_items: [158], catch_rate_items: { 25 => 146 }
    }
    @capsule = CraftedAdventureLoader::TimeCapsule.new(gen1: gen1, gen2: gen2)
    @red = CraftedAdventureLoader::RecordCodec.new(game: :red, kind: :party)
    @crystal = CraftedAdventureLoader::RecordCodec.new(game: :crystal, kind: :party)
  end

  it "conversion preserves original and applies game defaults" do
    bytes = ["990053320016031901020304beef12345600000000000000000000aaaa010203043200530054005500560057"].pack("H*")
    result = @capsule.to_gen2(bytes)
    fields = @crystal.decode(result.converted)
    expect(result.original).to eq(bytes)
    expect(fields.values_at(
      :species, :item, :happiness, :caught_data, :special_attack, :special_defense
    )).to eq([1, 146, 70, 0, 80, 95])
    expect(fields[:ot_id]).to eq(0xbeef)
    expect(fields[:dvs]).to eq([10, 10, 10, 10])
    expect(CraftedAdventureLoader::Stats.shiny?(fields[:dvs])).to be(true)

    converted = @red.decode(@capsule.to_gen1(result.converted).converted)
    expect(converted.values_at(
      :species, :type1, :type2, :catch_rate, :special, :box_level
    )).to eq([153, 22, 3, 146, 80, 0])
  end

  it "restrictions report every offending slot" do
    fields = @crystal.decode("\0" * @crystal.length)
    valid = @crystal.encode(fields.merge(species: 1))
    invalid = @crystal.encode(fields.merge(species: 152, moves: [1, 166, 0, 0], item: 158))
    expect(@capsule.party_restrictions([valid, invalid])).to eq([{ slot: 1, issues: %i[species moves mail] }])
    expect { @capsule.to_gen1(invalid) }.to raise_error(ArgumentError)
    expect(@capsule.party_restrictions([valid], roster: [253])).to eq([{ slot: 0, issues: [:species] }])
    expect { @capsule.to_gen1(valid, roster_species: 253) }.to raise_error(ArgumentError, /species/)
  end

  it "derived hp uses dv low bits and rounded square root" do
    stats = CraftedAdventureLoader::Stats.derive({ hp: 40, attack: 40 }, { level: 100, dvs: [1, 0, 1, 1], hp_exp: 10 })
    expect(stats).to eq({ max_hp: 213, attack: 87 })
  end
end
