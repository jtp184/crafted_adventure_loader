require_relative "../lib/crafted_adventure_loader"

RSpec.describe CraftedAdventureLoader::LinkExchange do
  it "maps all 25 ordered game pairs to the handheld room and packet family" do
    modes = CraftedAdventureLoader::LinkMode.matrix
    expect(modes.size).to eq(25)
    expect(modes.map { |mode| [mode.handheld, mode.appliance] }.uniq.size).to eq(25)
    expect(modes.count(&:conversion?)).to eq(12)
    expect(modes.count(&:gen1_wire?)).to eq(16)
    expect(modes.count { |mode| mode.handheld_room == :time_capsule }).to eq(6)
  end

  it "round-trips the native Gen II random, party, patch and mail buffers" do
    mode = CraftedAdventureLoader::LinkMode.new(handheld: :silver, appliance: :crystal)
    exchange = described_class.new(mode)
    name = "\x80".b + "\x50" * 10
    member = CraftedAdventureLoader::PartyPacket::Member.new(
      species: 1, record: "\x01\xfe".b + "\0" * 46, ot: name, nickname: name
    )
    party = CraftedAdventureLoader::PartyPacket::Party.new(trainer_name: name, trainer_id: 42, members: [member])
    random = (1..10).to_a.pack("C*")
    mail = ["\xfe".b + "\0" * 32 + "\xfe".b + "\0" * 13] * 6
    frame = exchange.encode(party, random: random, mail: mail)
    expect([frame.random.bytesize, frame.party.bytesize, frame.patches.bytesize, frame.mail.bytesize]).to eq(
      [17, 450, 200, 390]
    )
    expect(frame.mail.getbyte(5)).to eq(0x21)
    expect(frame.mail.getbyte(203)).to eq(0xff)
    expect(frame.mail.getbyte(287)).to eq(1)
    expect(exchange.decode(frame).to_h).to eq(random: random, party: party, mail: mail)
    expect(exchange.encode_action(2)).to eq(0x72)
    expect(exchange.decode_action(0x7f)).to eq(15)
    expect(exchange.decode_action(0x62)).to be_nil
  end
end
