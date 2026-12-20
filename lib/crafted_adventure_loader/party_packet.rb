module CraftedAdventureLoader
  # Fixed party and patch-list buffers. The serial transport owns synchronization.
  class PartyPacket
    SLOT_COUNT = 6
    PREFIX = "\xfd".b * 6
    PATCH_PREFIX = "\xfd".b * 3
    PATCH_LENGTH = 200
    PATCH_START = 19
    PATCH_SECTION = 252
    NAME_LENGTH = NameCodec::LENGTH

    Member = Struct.new(:species, :record, :ot, :nickname, keyword_init: true)
    Party = Struct.new(:trainer_name, :trainer_id, :members, keyword_init: true)

    def initialize(game:, time_capsule: false)
      @gen1 = time_capsule || GAMES.fetch(game.to_sym) == "pokered"
      @codec = RecordCodec.new(game: @gen1 ? :red : game, kind: :party)
      @patch_size = SLOT_COUNT * @codec.length + (@gen1 ? 0 : 2)
      @body_size = PATCH_START + @patch_size + SLOT_COUNT * NAME_LENGTH * 2
    end

    def encode(party)
      count = party.members.size
      raise ArgumentError, "Expected one to six party members" unless count.between?(1, SLOT_COUNT)

      validate_name(party.trainer_name)
      ids = party.members.map do |member|
        @codec.decode(member.record)
        validate_name(member.ot)
        validate_name(member.nickname)
        unless member.species.is_a?(Integer) && member.species.between?(0, 253)
          raise ArgumentError, "Party species conflicts with serial framing"
        end

        member.species
      end
      id = "".b
      unless @gen1
        unless party.trainer_id.is_a?(Integer) && party.trainer_id.between?(0, 65535)
          raise ArgumentError, "Invalid trainer ID"
        end

        id = [party.trainer_id].pack("n")
      end
      header = party.trainer_name.b + [count, *ids, 255].pack("C*").ljust(8, "\0")
      records = padded(party, :record, @codec.length)
      patchable = (id + records).bytes
      header_and_names = header + padded(party, :ot, NAME_LENGTH) + padded(party, :nickname, NAME_LENGTH)
      if header_and_names.include?("\xfe".b)
        raise ArgumentError, "Unpatchable serial idle byte in party header or names"
      end
      patches = patchable.each_slice(PATCH_SECTION).flat_map do |section|
        section.each_index.select { |index| section[index] == 254 }.map { |index| index + 1 } + [255]
      end
      raise ArgumentError, "Party exceeds the patch list capacity" if patches.size > PATCH_LENGTH - 10

      escaped = patchable.map { |byte| byte == 254 ? 255 : byte }.pack("C*")
      body = header + escaped + header_and_names.byteslice(PATCH_START..)
      patch = PATCH_PREFIX + "\0" * 7 + patches.pack("C*").ljust(PATCH_LENGTH - 7, "\0")
      [PREFIX + body, patch]
    end

    def decode(packet, patch)
      unless packet.start_with?(PREFIX) && packet.bytesize == PREFIX.bytesize + @body_size &&
             patch.start_with?(PATCH_PREFIX) && patch.bytesize == PATCH_PREFIX.bytesize + PATCH_LENGTH
        raise ArgumentError, "Invalid party or patch buffer"
      end

      body = packet.byteslice(PREFIX.bytesize..)
      count = body.getbyte(NAME_LENGTH)
      ids = body.byteslice(NAME_LENGTH + 1, SLOT_COUNT + 1).bytes
      unless count.between?(1, SLOT_COUNT) && ids[count] == 255 && ids.first(count).none? { |id| id >= 254 }
        raise ArgumentError, "Invalid party roster"
      end

      restore_patches(body, patch.byteslice(10..).bytes)
      record_start = PATCH_START + (@gen1 ? 0 : 2)
      names_start = PATCH_START + @patch_size
      members = ids.first(count).map.with_index do |species, index|
        Member.new(species: species,
                   record: body.byteslice(record_start + index * @codec.length, @codec.length),
                   ot: body.byteslice(names_start + index * NAME_LENGTH, NAME_LENGTH),
                   nickname: body.byteslice(names_start + (index + SLOT_COUNT) * NAME_LENGTH, NAME_LENGTH))
      end
      Party.new(trainer_name: body.byteslice(0, NAME_LENGTH),
                trainer_id: @gen1 ? nil : body.byteslice(PATCH_START, 2).unpack1("n"),
                members: members)
    end

    private

    def padded(party, field, width)
      party.members.map { |member| member.public_send(field).b }.join.ljust(SLOT_COUNT * width, "\0")
    end

    def validate_name(name)
      raise ArgumentError, "Expected #{NAME_LENGTH} name bytes" unless name.bytesize == NAME_LENGTH
    end

    def restore_patches(body, patches)
      section = 0
      patches.each do |offset|
        if offset == 255
          section += 1
          return if section == 2
          next
        end
        next if [0, 253, 254].include?(offset)

        index = section * PATCH_SECTION + offset - 1
        unless index < @patch_size && body.getbyte(PATCH_START + index) == 255
          raise ArgumentError, "Invalid party patch offset"
        end

        body.setbyte(PATCH_START + index, 254)
      end
      raise ArgumentError, "Missing party patch terminator"
    end
  end
end
