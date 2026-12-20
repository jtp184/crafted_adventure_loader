module CraftedAdventureLoader
  class PartyBuilder
    def initialize(catalog)
      @catalog = catalog
      @codec = RecordCodec.new(game: catalog.fetch(:game), kind: :party)
      @names = NameCodec.new(catalog.fetch(:charmap))
    end

    def defaults(species:, level:, trainer_id:, shiny: false)
      mon = @catalog.fetch(:pokemon).find { |entry| entry.fetch(:id) == species }
      raise ArgumentError, "Species has no base stat data" unless mon
      raise ArgumentError, "Expected level 1–100 for derived defaults" unless level.between?(1, 100)

      fields = @codec.decode("\0" * @codec.length)
      fields.merge!(species: species, level: level, ot_id: trainer_id,
                    dvs: shiny ? Stats.shiny_dvs : [15, 15, 15, 15])
      if fields.key?(:box_level)
        fields[:box_level] = level
        fields[:type1], fields[:type2] = mon.fetch(:types)
        fields[:catch_rate] = mon.fetch(:catch_rate)
      else
        fields[:happiness] = 70
      end
      fields.merge!(Stats.derive(mon.fetch(:base_stats), fields))
      fields[:hp] = fields.fetch(:max_hp)
      fields
    end

    def member(fields, ot:, nickname:)
      {
        record: @codec.encode(fields).unpack1("H*"),
        ot: @names.encode(ot).unpack1("H*"),
        nickname: @names.encode(nickname).unpack1("H*")
      }
    end
  end
end
