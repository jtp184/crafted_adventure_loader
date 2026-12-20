module CraftedAdventureLoader
  class RecordCodec
    # Field widths from constants/pokemon_data_constants.asm in the pret trees.
    COMMON = {
      moves: :bytes4, ot_id: 2, experience: 3,
      hp_exp: 2, attack_exp: 2, defense_exp: 2, speed_exp: 2, special_exp: 2,
      dvs: :dvs, pp: :pp
    }.freeze
    GEN1_BOX = {
      species: 1, hp: 2, box_level: 1, status: 1, type1: 1, type2: 1,
      catch_rate: 1, **COMMON
    }.freeze
    GEN1_PARTY = GEN1_BOX.merge(
      level: 1, max_hp: 2, attack: 2, defense: 2, speed: 2, special: 2
    ).freeze
    GEN2_START = { species: 1, item: 1, **COMMON, happiness: 1, pokerus: 1 }.freeze
    GEN2_PARTY_TAIL = {
      status: 1, reserved_party: 1, hp: 2, max_hp: 2, attack: 2, defense: 2,
      speed: 2, special_attack: 2, special_defense: 2
    }.freeze
    WIDTHS = { bytes4: 4, dvs: 2, pp: 4 }.freeze

    attr_reader :length

    def initialize(game:, kind:)
      checkout = GAMES.fetch(game.to_sym)
      kind = kind.to_sym
      raise ArgumentError, "Expected box or party" unless %i[box party].include?(kind)

      @layout = if checkout == "pokered"
        kind == :box ? GEN1_BOX : GEN1_PARTY
      else
        caught_field = checkout == "pokecrystal" ? :caught_data : :reserved_box
        box = GEN2_START.merge(caught_field => 2, level: 1)
        kind == :box ? box : box.merge(GEN2_PARTY_TAIL)
      end
      @length = @layout.values.sum { |type| WIDTHS.fetch(type, type) }
    end

    def decode(record)
      raise ArgumentError, "Expected #{@length} record bytes" unless record.bytesize == @length

      offset = 0
      @layout.to_h do |field, type|
        width = WIDTHS.fetch(type, type)
        bytes = record.byteslice(offset, width)
        offset += width
        value = case type
        when :bytes4 then bytes.bytes
        when :dvs then bytes.unpack1("H*").chars.map { |digit| digit.to_i(16) }
        when :pp then bytes.bytes.map { |byte| { remaining: byte & 63, ups: byte >> 6 } }
        else bytes.bytes.reduce(0) { |number, byte| (number << 8) | byte }
        end
        [field, value]
      end
    end

    def encode(fields)
      @layout.map do |field, type|
        value = fields.fetch(field)
        case type
        when :bytes4
          values(value, 4).map { |byte| unsigned(byte, 8) }.pack("C*")
        when :dvs
          digits = values(value, 4).map { |dv| unsigned(dv, 4).to_s(16) }
          [digits.join].pack("H*")
        when :pp
          values(value, 4).map do |pp|
            (unsigned(pp.fetch(:ups), 2) << 6) | unsigned(pp.fetch(:remaining), 6)
          end.pack("C*")
        else
          number = unsigned(value, type * 8)
          Array.new(type) { |index| (number >> (8 * (type - index - 1))) & 255 }.pack("C*")
        end
      end.join.b
    end

    private

    def values(value, count)
      raise ArgumentError, "Expected #{count} entries" unless value.is_a?(Array) && value.size == count

      value
    end

    def unsigned(value, bits)
      unless value.is_a?(Integer) && value.between?(0, (1 << bits) - 1)
        raise ArgumentError, "Expected an unsigned #{bits}-bit integer"
      end

      value
    end
  end
end
