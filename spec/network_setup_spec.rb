require_relative "../lib/crafted_adventure_loader/network_setup"

RSpec.describe CraftedAdventureLoader::NetworkSetup do
  let(:status) { Struct.new(:success?).new(true) }

  def fake_network(failure: nil)
    @commands = []
    @time = 0
    runner = lambda do |*args|
      @commands << args
      result = case args[6]
      when "GetDeviceByIpIface" then 'o "/org/freedesktop/NetworkManager/Devices/3"'
      when "CheckpointCreate" then 'o "/org/freedesktop/NetworkManager/Checkpoint/7"'
      else ""
      end
      [result, "", Struct.new(:success?).new(!args.include?(failure))]
    end
    described_class.new(interface: "wlan0", command: runner, clock: -> { @time })
  end

  it "applies an access point within a rollback checkpoint and confirms it" do
    setup = fake_network
    setup.switch(mode: "access_point", ssid: "Cable Club", password: "test-pass")
    expect(@commands[1]).to include("CheckpointCreate", "120")
    expect(@commands[2]).to include("ap", "shared", "Cable Club")
    expect(setup).to be_pending
    setup.confirm
    expect(@commands.last).to include("CheckpointDestroy")
    expect(setup).not_to be_pending
  end

  it "lets an unconfirmed Wi-Fi change expire and refuses a late confirmation" do
    setup = fake_network
    setup.switch(mode: "wifi", ssid: "Home", password: "")
    expect(@commands[2]).to include("infrastructure", "auto")
    @time = 121
    expect(setup).not_to be_pending
    expect { setup.confirm }.to raise_error(described_class::Error)
    expect(@commands.flatten).not_to include("CheckpointDestroy")
  end

  it "requests immediate rollback when activation fails" do
    setup = fake_network(failure: "up")
    expect { setup.switch(mode: "wifi", ssid: "Home", password: "") }.to raise_error(described_class::Error)
    expect(@commands.last).to include("CheckpointRollback")
    expect(setup).not_to be_pending
  end
end
