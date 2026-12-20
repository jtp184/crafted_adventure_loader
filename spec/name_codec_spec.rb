require_relative "../lib/crafted_adventure_loader"

RSpec.describe CraftedAdventureLoader::NameCodec do
  it "independent fields and padding" do
    codec = CraftedAdventureLoader::NameCodec.new([
      { token: "A", byte: 0x80 }, { token: "B", byte: 0x81 },
      { token: "<AB>", byte: 0x82 }, { token: "α", byte: 0x80 }
    ])
    ot = ["8050505050505050505050"].pack("H*")
    nickname = ["8281505050505050505050"].pack("H*")
    expect(codec.encode("α")).to eq(ot)
    expect(codec.encode("<AB>B")).to eq(nickname)
    expect(codec.decode(ot)).to eq({ text: "A", raw: ot })
    nickname.setbyte(10, 0xff)
    expect(codec.decode(nickname)).to eq({ text: "<AB>B", raw: nickname })
    expect { codec.encode("A" * 11) }.to raise_error(ArgumentError)
    expect { codec.decode(ot.byteslice(1..)) }.to raise_error(ArgumentError)
  end
end
