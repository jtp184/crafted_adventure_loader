require "minitest/autorun"
require_relative "../lib/crafted_adventure_loader"

class RecordCodecTest < Minitest::Test
  GEN1_BOX = ["ff1234fe80abcd99010203ffbeef1234560102030405060708090aa5f000417fff"].pack("H*")
  GEN1_TAIL = ["ee112233445566778899aa"].pack("H*")
  GEN2_BOX = ["fff9010203ffbeef1234560102030405060708090aa5f000417ffffedcabcdfe"].pack("H*")
  GEN2_TAIL = ["80de1234112233445566778899aabbcc"].pack("H*")

  def test_all_box_and_party_layouts
    CraftedAdventureLoader::GAMES.each_key do |game|
      gen1 = %i[red blue].include?(game)
      box, tail = gen1 ? [GEN1_BOX, GEN1_TAIL] : [GEN2_BOX, GEN2_TAIL]

      { box: box, party: box + tail }.each do |kind, bytes|
        codec = CraftedAdventureLoader::RecordCodec.new(game: game, kind: kind)
        assert_equal(gen1 ? { box: 33, party: 44 }[kind] : { box: 32, party: 48 }[kind], codec.length)
        fields = codec.decode(bytes)
        assert_equal 0xff, fields[:species]
        assert_equal 0xbeef, fields[:ot_id]
        assert_equal 0x123456, fields[:experience]
        assert_equal 0x090a, fields[:special_exp]
        assert_equal [10, 5, 15, 0], fields[:dvs]
        assert_equal({ remaining: 63, ups: 3 }, fields[:pp].last)
        assert_equal bytes, codec.encode(fields)
        assert_raises(ArgumentError) { codec.decode(bytes + "\x00") }
        assert_raises(ArgumentError) { codec.decode(bytes.byteslice(1..)) }
        assert_raises(ArgumentError) { codec.encode(fields.merge(species: 256)) }

        if gen1
          assert_equal 0x1234, fields[:hp]
          assert_equal 0x99, fields[:catch_rate]
          assert_equal 0x99aa, fields[:special] if kind == :party
        else
          assert_equal 0xabcd, fields[game == :crystal ? :caught_data : :reserved_box]
          assert_equal 0xfe, fields[:level]
          if kind == :party
            assert_equal 0xde, fields[:reserved_party]
            assert_equal 0xbbcc, fields[:special_defense]
          end
        end
      end
    end
  end

  def test_editing_fields_changes_only_their_bytes
    codec = CraftedAdventureLoader::RecordCodec.new(game: :red, kind: :box)
    fields = codec.decode(GEN1_BOX)
    expected = GEN1_BOX.dup
    expected[14, 3] = "\xfe\xdc\xba".b
    expected.setbyte(31, 0x85)
    fields[:experience] = 0xfedcba
    fields[:pp][2] = { remaining: 5, ups: 2 }
    assert_equal expected, codec.encode(fields)
  end
end
