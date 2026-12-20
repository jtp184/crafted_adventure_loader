require_relative "../lib/crafted_adventure_loader"

RSpec.describe CraftedAdventureLoader::RecordCodec do
  GEN1_BOX = ["ff1234fe80abcd99010203ffbeef1234560102030405060708090aa5f000417fff"].pack("H*")
  GEN1_TAIL = ["ee112233445566778899aa"].pack("H*")
  GEN2_BOX = ["fff9010203ffbeef1234560102030405060708090aa5f000417ffffedcabcdfe"].pack("H*")
  GEN2_TAIL = ["80de1234112233445566778899aabbcc"].pack("H*")

  it "all box and party layouts" do
    CraftedAdventureLoader::GAMES.each_key do |game|
      gen1 = %i[red blue].include?(game)
      box, tail = gen1 ? [GEN1_BOX, GEN1_TAIL] : [GEN2_BOX, GEN2_TAIL]

      { box: box, party: box + tail }.each do |kind, bytes|
        codec = CraftedAdventureLoader::RecordCodec.new(game: game, kind: kind)
        expect(codec.length).to eq(gen1 ? { box: 33, party: 44 }[kind] : { box: 32, party: 48 }[kind])
        fields = codec.decode(bytes)
        expect(fields[:species]).to eq(0xff)
        expect(fields[:ot_id]).to eq(0xbeef)
        expect(fields[:experience]).to eq(0x123456)
        expect(fields[:special_exp]).to eq(0x090a)
        expect(fields[:dvs]).to eq([10, 5, 15, 0])
        expect(fields[:pp].last).to eq({ remaining: 63, ups: 3 })
        expect(codec.encode(fields)).to eq(bytes)
        expect { codec.decode(bytes + "\x00") }.to raise_error(ArgumentError)
        expect { codec.decode(bytes.byteslice(1..)) }.to raise_error(ArgumentError)
        expect { codec.encode(fields.merge(species: 256)) }.to raise_error(ArgumentError)

        if gen1
          expect(fields[:hp]).to eq(0x1234)
          expect(fields[:catch_rate]).to eq(0x99)
          expect(fields[:special]).to eq(0x99aa) if kind == :party
        else
          expect(fields[game == :crystal ? :caught_data : :reserved_box]).to eq(0xabcd)
          expect(fields[:level]).to eq(0xfe)
          if kind == :party
            expect(fields[:reserved_party]).to eq(0xde)
            expect(fields[:special_defense]).to eq(0xbbcc)
          end
        end
      end
    end
  end

  it "editing fields changes only their bytes" do
    codec = CraftedAdventureLoader::RecordCodec.new(game: :red, kind: :box)
    fields = codec.decode(GEN1_BOX)
    expected = GEN1_BOX.dup
    expected[14, 3] = "\xfe\xdc\xba".b
    expected.setbyte(31, 0x85)
    fields[:experience] = 0xfedcba
    fields[:pp][2] = { remaining: 5, ups: 2 }
    expect(codec.encode(fields)).to eq(expected)
  end
end
