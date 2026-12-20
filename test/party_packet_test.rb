require "minitest/autorun"
require_relative "../lib/crafted_adventure_loader"

class PartyPacketTest < Minitest::Test
  Packet = CraftedAdventureLoader::PartyPacket

  def test_gen_two_packet_offsets_and_patches
    codec = Packet.new(game: :crystal)
    name = "\x80".b + "\x50" * 10
    record = "\x01\xfe".b + "\0" * 46
    member = Packet::Member.new(species: 253, record: record, ot: name, nickname: name)
    party = Packet::Party.new(trainer_name: name, trainer_id: 0xfefe, members: [member] * 6)
    data, patch = codec.encode(party)

    assert_equal 447, data.bytesize
    assert_equal [1, 2, 4, 52, 100, 148, 196, 244, 255, 255], patch.byteslice(10, 10).bytes
    assert_equal "\xfd".b * 6 + name + "\x06".b, data.byteslice(0, 18)
    assert_equal party, codec.decode(data, patch)
    patch.setbyte(10, 252)
    assert_raises(ArgumentError) { codec.decode(data, patch) }
  end

  def test_time_capsule_uses_gen_one_layout_and_second_patch_section
    codec = Packet.new(game: :silver, time_capsule: true)
    name = "\x50" * 11
    record = "\0".b * 43 + "\xfe".b
    member = Packet::Member.new(species: 153, record: record, ot: name, nickname: name)
    party = Packet::Party.new(trainer_name: name, members: [member] * 6)
    data, patch = codec.encode(party)

    assert_equal 421, data.bytesize
    assert_equal [44, 88, 132, 176, 220, 255, 12, 255], patch.byteslice(10, 8).bytes
    assert_equal party, codec.decode(data, patch)
  end
end
