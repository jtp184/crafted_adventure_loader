require "minitest/autorun"
require_relative "../lib/crafted_adventure_loader"

class NameCodecTest < Minitest::Test
  def test_independent_fields_and_padding
    codec = CraftedAdventureLoader::NameCodec.new([
      { token: "A", byte: 0x80 }, { token: "B", byte: 0x81 },
      { token: "<AB>", byte: 0x82 }, { token: "α", byte: 0x80 }
    ])
    ot = ["8050505050505050505050"].pack("H*")
    nickname = ["8281505050505050505050"].pack("H*")
    assert_equal ot, codec.encode("α")
    assert_equal nickname, codec.encode("<AB>B")
    assert_equal({ text: "A", raw: ot }, codec.decode(ot))
    nickname.setbyte(10, 0xff)
    assert_equal({ text: "<AB>B", raw: nickname }, codec.decode(nickname))
    assert_raises(ArgumentError) { codec.encode("A" * 11) }
    assert_raises(ArgumentError) { codec.decode(ot.byteslice(1..)) }
  end
end
