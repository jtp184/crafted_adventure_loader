require "csv"

module CraftedAdventureLoader
  class FrameReplay
    def initialize(mode)
      @mode = mode
      @exchange = LinkExchange.new(mode)
    end

    def peer(random:, party:, patches:, mail: nil, direction: "outgoing")
      unless %w[outgoing incoming].include?(direction)
        raise ArgumentError, "Expected outgoing or incoming trace direction"
      end

      raise ArgumentError, "Gen I captures do not carry mail" if mail && @mode.gen1_wire?

      wire = LinkExchange::Frame.new(
        random: read(random, direction), party: read(party, direction), patches: read(patches, direction)
      )
      if mail
        wire.mail = read(mail, direction, alignment: %w[fd 20])
      elsif !@mode.gen1_wire?
        # Older captures omit the mail transfer.
        wire.mail = LinkExchange::MAIL_PREFIX +
          "\0" * ((LinkExchange::MAIL_BODY + LinkExchange::MAIL_METADATA) * LinkExchange::SLOTS) +
          "\xff".b + "\0" * (LinkExchange::MAIL_PATCHES - 1)
      end

      decoded = @exchange.decode(wire)
      party = decoded.party
      peer = {
        trainer_name: party.trainer_name.unpack1("H*"), trainer_id: party.trainer_id,
        members: party.members.map do |member|
          { species: member.species, record: member.record.unpack1("H*"),
            ot: member.ot.unpack1("H*"), nickname: member.nickname.unpack1("H*") }
        end
      }
      source = direction == "outgoing" ? @mode.handheld : @mode.appliance
      wire_game = @mode.wire_game_for(source)
      peer[:game] = wire_game.to_s if source != wire_game
      peer[:mail] = decoded.mail.map { |entry| entry.unpack1("H*") } if mail
      peer
    end

    private

    def read(path, direction, alignment: %w[fd fd])
      rows = CSV.read(path, headers: true)
      unless rows.headers == %w[ticks clock outgoing incoming] && rows.size >= 2
        raise ArgumentError, "Invalid serial capture headers or preamble"
      end

      previous = -1
      bytes = rows.map do |row|
        ticks = Integer(row.fetch("ticks"), 10)
        byte = row.fetch(direction)
        unless ticks > previous && %w[1 2].include?(row.fetch("clock")) && byte&.match?(/\A[\da-f]{2}\z/i)
          raise ArgumentError, "Invalid serial capture row"
        end

        previous = ticks
        byte
      end
      unless bytes.first(2).map(&:downcase) == alignment
        raise ArgumentError, "Invalid serial capture alignment"
      end

      [bytes.drop(2).join].pack("H*")
    end
  end
end
