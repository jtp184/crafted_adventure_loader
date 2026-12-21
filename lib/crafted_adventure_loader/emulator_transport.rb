require "csv"
require "open3"
require "tmpdir"

module CraftedAdventureLoader
  # Exchanges aligned buffers through the original ROM serial routines.
  class EmulatorTransport
    SEND = 0xc800
    RECEIVE = 0xcb00
    RETURN = 0xc000
    Endpoint = Struct.new(:rom, :symbols)

    def initialize(probe:, roots:)
      @probe = File.expand_path(probe)
      @roots = roots
    end

    def exchange_frames(mode, handheld_frame:, appliance_frame:)
      left = endpoint(mode.handheld)
      right = endpoint(mode.appliance)
      Dir.mktmpdir("crafted-adventure-link") do |directory|
        phases = %i[random party patches]
        phases << :mail unless mode.gen1_wire?
        phases.to_h do |phase|
          outgoing = handheld_frame.public_send(phase)
          incoming = appliance_frame.public_send(phase)
          raise ArgumentError, "Mismatched emulator transfer sizes" unless outgoing && incoming && outgoing.bytesize == incoming.bytesize

          routine = phase == :mail ? "ExchangeBytes" : "Serial_ExchangeBytes"
          trace = exchange(directory, left, right, outgoing, incoming, routine)
          alignment = phase == :mail ? "\xfd\x20".b : "\xfd\xfd".b
          verify_trace(trace, outgoing, incoming, alignment)
          [phase, trace]
        end
      end
    end

    private

    def endpoint(game)
      basename = File.join(@roots.fetch(GAMES.fetch(game)), "poke#{game}")
      addresses = File.readlines("#{basename}.sym").filter_map do |line|
        match = line.match(/^([\da-f]+):([\da-f]+) (\S+)$/i)
        [match[3], [match[1].to_i(16), match[2].to_i(16)]] if match
      end.to_h
      Endpoint.new("#{basename}.gbc", addresses)
    end

    def exchange(directory, left, right, outgoing, incoming, routine)
      paths = ["left", "right"].map { |side| File.join(directory, side) }
      write_setup(paths[0], left, outgoing, 2, routine)
      write_setup(paths[1], right, incoming, 1, routine)
      trace, error, status = Open3.capture3(@probe, left.rom, paths[0], right.rom, paths[1])
      raise error unless status.success?

      trace
    end

    def write_setup(path, endpoint, bytes, clock_role, routine)
      symbols = endpoint.symbols
      send = symbols.fetch("hSerialSend") { symbols.fetch("hSerialSendData") }.last
      pokes = {
        symbols.fetch("hSerialConnectionStatus").last => clock_role,
        send => 0xfe,
        0xff01 => 0xfd, 0xff02 => clock_role == 1 ? 0x80 : 0x01, 0xffff => 8
      }
      bytes.each_byte.with_index { |byte, index| pokes[SEND + index] = byte }
      File.open(path, "w") do |file|
        pokes.each { |address, value| file.puts("poke %x %x" % [address, value]) }
        file.puts("hl %x" % SEND, "bc %x" % (bytes.bytesize + 1), "de %x" % RECEIVE)
        file.puts("link %x %x %x" % [*symbols.fetch(routine), RETURN])
      end
    end

    def verify_trace(trace, outgoing, incoming, alignment)
      rows = CSV.parse(trace, headers: true)
      # The ISR sends the seeded FD then repeats the frame’s first byte.
      # An extra clock captures the final queued byte.
      [[outgoing, "outgoing"], [incoming, "incoming"]].each do |expected, column|
        bytes = [rows.map { |row| row.fetch(column) }.join].pack("H*")
        aligned = alignment + expected
        next if bytes == aligned

        offset = bytes.bytes.each_index.find { |index| bytes.getbyte(index) != aligned.getbyte(index) }
        raise "Linked #{column} stream differed at byte #{offset || bytes.bytesize}"
      end
    end
  end
end
