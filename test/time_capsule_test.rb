require "minitest/autorun"
require_relative "../lib/crafted_adventure_loader"

class TimeCapsuleTest < Minitest::Test
  Loader = CraftedAdventureLoader

  def setup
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
    @capsule = Loader::TimeCapsule.new(gen1: gen1, gen2: gen2)
    @red = Loader::RecordCodec.new(game: :red, kind: :party)
    @crystal = Loader::RecordCodec.new(game: :crystal, kind: :party)
  end

  def test_conversion_preserves_original_and_applies_game_defaults
    bytes = ["990053320016031901020304beef12345600000000000000000000aaaa010203043200530054005500560057"].pack("H*")
    result = @capsule.to_gen2(bytes)
    fields = @crystal.decode(result.converted)
    assert_equal bytes, result.original
    assert_equal [1, 146, 70, 0, 80, 95], fields.values_at(
      :species, :item, :happiness, :caught_data, :special_attack, :special_defense
    )
    assert_equal 0xbeef, fields[:ot_id]
    assert_equal [10, 10, 10, 10], fields[:dvs]
    assert Loader::Stats.shiny?(fields[:dvs])

    converted = @red.decode(@capsule.to_gen1(result.converted).converted)
    assert_equal [153, 22, 3, 146, 80, 0], converted.values_at(
      :species, :type1, :type2, :catch_rate, :special, :box_level
    )
  end

  def test_restrictions_report_every_offending_slot
    fields = @crystal.decode("\0" * @crystal.length)
    valid = @crystal.encode(fields.merge(species: 1))
    invalid = @crystal.encode(fields.merge(species: 152, moves: [1, 166, 0, 0], item: 158))
    assert_equal [{ slot: 1, issues: %i[species moves mail] }], @capsule.party_restrictions([valid, invalid])
    assert_raises(ArgumentError) { @capsule.to_gen1(invalid) }
  end

  def test_derived_hp_uses_dv_low_bits_and_rounded_square_root
    stats = Loader::Stats.derive({ hp: 40, attack: 40 }, { level: 100, dvs: [1, 0, 1, 1], hp_exp: 10 })
    assert_equal({ max_hp: 213, attack: 87 }, stats)
  end
end
