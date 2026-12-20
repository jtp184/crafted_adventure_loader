require "csv"

module CraftedAdventureLoader
  class FrameReplay
    def initialize(mode)
      raise ArgumentError, "Frame replay currently requires a native game pairing" if mode.conversion?

      @mode = mode
      @exchange = LinkExchange.new(mode)
    end

    def peer(random:, party:, patches:, direction: "outgoing")
      unless %w[outgoing incoming].include?(direction)
        raise ArgumentError, "Expected outgoing or incoming trace direction"
      end

      wire = LinkExchange::Frame.new(
        random: read(random, direction), party: read(party, direction), patches: read(patches, direction)
      )
      # The linked matrix records these three transfers. Use an empty mail
      # frame for this fixture since the capture omits the mail transaction.
      unless @mode.gen1_wire?
        wire.mail = LinkExchange::MAIL_PREFIX +
          "\0" * ((LinkExchange::MAIL_BODY + LinkExchange::MAIL_METADATA) * LinkExchange::SLOTS) +
          "\xff".b + "\0" * (LinkExchange::MAIL_PATCHES - 1)
      end

      decoded = @exchange.decode(wire).party
      {
        trainer_name: decoded.trainer_name.unpack1("H*"), trainer_id: decoded.trainer_id,
        members: decoded.members.map do |member|
          { species: member.species, record: member.record.unpack1("H*"),
            ot: member.ot.unpack1("H*"), nickname: member.nickname.unpack1("H*") }
        end
      }
    end

    private

    def read(path, direction)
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
      unless bytes.first(2).map(&:downcase) == %w[fd fd]
        raise ArgumentError, "Invalid serial capture alignment"
      end

      [bytes.drop(2).join].pack("H*")
    end
  end
end
