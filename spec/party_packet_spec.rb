require_relative "../lib/crafted_adventure_loader"

RSpec.describe CraftedAdventureLoader::PartyPacket do

  it "gen two packet offsets and patches" do
    codec = described_class.new(game: :crystal)
    name = "\x80".b + "\x50" * 10
    record = "\x01\xfe".b + "\0" * 46
    member = CraftedAdventureLoader::PartyPacket::Member.new(species: 253, record: record, ot: name, nickname: name)
    party = CraftedAdventureLoader::PartyPacket::Party.new(trainer_name: name, trainer_id: 0xfefe, members: [member] * 6)
    data, patch = codec.encode(party)

    expect(data.bytesize).to eq(447)
    expect(patch.byteslice(10, 10).bytes).to eq([1, 2, 4, 52, 100, 148, 196, 244, 255, 255])
    expect(data.byteslice(0, 18)).to eq("\xfd".b * 6 + name + "\x06".b)
    expect(codec.decode(data, patch)).to eq(party)
    patch.setbyte(10, 252)
    expect { codec.decode(data, patch) }.to raise_error(ArgumentError)
  end

  it "time capsule uses gen one layout and second patch section" do
    codec = described_class.new(game: :silver, time_capsule: true)
    name = "\x50" * 11
    record = "\0".b * 43 + "\xfe".b
    member = CraftedAdventureLoader::PartyPacket::Member.new(species: 153, record: record, ot: name, nickname: name)
    party = CraftedAdventureLoader::PartyPacket::Party.new(trainer_name: name, members: [member] * 6)
    data, patch = codec.encode(party)

    expect(data.bytesize).to eq(421)
    expect(patch.byteslice(10, 8).bytes).to eq([44, 88, 132, 176, 220, 255, 12, 255])
    expect(codec.decode(data, patch)).to eq(party)
  end
end
