module CraftedAdventureLoader
  # Buffer-level exchange boundary. A serial adapter supplies framing and clocking.
  class LinkExchange
    Frame = Struct.new(:random, :party, :patches, :mail, keyword_init: true)
    Peer = Struct.new(:random, :party, :mail, keyword_init: true)
    RANDOM_PREFIX = "\xfd".b * 7
    PARTY_TAIL = 3
    PATCH_WIRE_LENGTH = 200
    MAIL_PREFIX = "\x20".b * 5
    MAIL_BODY = 33
    MAIL_METADATA = 14
    MAIL_PATCHES = 103
    SLOTS = 6

    def initialize(mode)
      @mode = mode
      @packet = PartyPacket.new(game: mode.handheld, time_capsule: mode.gen1_wire?)
    end

    def encode(party, random:, mail: nil)
      validate_random(random)
      data, patches = @packet.encode(party)
      Frame.new(random: RANDOM_PREFIX + random.b, party: data + "\0" * PARTY_TAIL,
                patches: patches.byteslice(0, PATCH_WIRE_LENGTH),
                mail: @mode.gen1_wire? ? nil : encode_mail(mail || ["\0" * (MAIL_BODY + MAIL_METADATA)] * SLOTS))
    end

    def decode(frame)
      unless frame.random.bytesize == 17 && frame.random.start_with?(RANDOM_PREFIX) &&
             frame.party.bytesize >= PARTY_TAIL && frame.patches.bytesize == PATCH_WIRE_LENGTH
        raise ArgumentError, "Invalid link exchange buffers"
      end

      random = frame.random.byteslice(7, 10)
      validate_random(random)
      party = @packet.decode(frame.party.byteslice(0...-PARTY_TAIL), frame.patches + "\0" * 3)
      mail = @mode.gen1_wire? ? nil : decode_mail(frame.mail)
      Peer.new(random: random, party: party, mail: mail)
    end

    def encode_action(action)
      unless action.is_a?(Integer) && action.between?(0, 15)
        raise ArgumentError, "Expected a link action nybble"
      end

      @mode.action_prefix | action
    end

    def decode_action(byte)
      byte & 15 if (byte & 0xf0) == @mode.action_prefix
    end

    private

    def validate_random(random)
      unless random.bytesize == 10 && random.bytes.all? { |byte| byte < 0xfd }
        raise ArgumentError, "Expected ten random bytes below 0xfd"
      end
    end

    def encode_mail(mail)
      unless mail.length == SLOTS && mail.all? { |entry| entry.bytesize == MAIL_BODY + MAIL_METADATA }
        raise ArgumentError, "Expected six native Gen II mail records"
      end

      body = mail.map { |entry| entry.byteslice(0, MAIL_BODY) }.join.b.tr("\xfe".b, "\x21")
      metadata = mail.map { |entry| entry.byteslice(MAIL_BODY, MAIL_METADATA) }.join.b
      offsets = metadata.bytes.each_index.select { |index| metadata.getbyte(index) == 254 }
      offsets.each { |index| metadata.setbyte(index, 255) }
      patches = [*offsets.map { |index| index + 1 }, 255].pack("C*").ljust(MAIL_PATCHES, "\0")
      MAIL_PREFIX + body + metadata + patches
    end

    def decode_mail(mail)
      body_size = MAIL_BODY * SLOTS
      metadata_size = MAIL_METADATA * SLOTS
      length = MAIL_PREFIX.bytesize + body_size + metadata_size + MAIL_PATCHES
      unless mail&.bytesize == length && mail.start_with?(MAIL_PREFIX)
        raise ArgumentError, "Invalid link mail buffer"
      end

      body = mail.byteslice(MAIL_PREFIX.bytesize, body_size).b.tr("\x21", "\xfe".b)
      metadata = mail.byteslice(MAIL_PREFIX.bytesize + body_size, metadata_size)
      patches = mail.byteslice(-MAIL_PATCHES, MAIL_PATCHES).bytes
      terminator = patches.index(255)
      raise ArgumentError, "Missing mail patch terminator" unless terminator

      patches.first(terminator).each do |offset|
        unless offset.between?(1, metadata_size) && metadata.getbyte(offset - 1) == 255
          raise ArgumentError, "Invalid mail patch offset"
        end

        metadata.setbyte(offset - 1, 254)
      end
      SLOTS.times.map do |slot|
        body.byteslice(slot * MAIL_BODY, MAIL_BODY) + metadata.byteslice(slot * MAIL_METADATA, MAIL_METADATA)
      end
    end
  end
end
