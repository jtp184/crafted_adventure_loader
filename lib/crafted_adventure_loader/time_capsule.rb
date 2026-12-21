module CraftedAdventureLoader
  class TimeCapsule
    Result = Struct.new(:original, :converted, :warnings, keyword_init: true)

    def initialize(gen1:, gen2:)
      @gen1_game = gen1.fetch(:game)
      @gen2_game = gen2.fetch(:game)
      raise ArgumentError, "Expected Gen I and Gen II catalogs" unless
        %w[pokered].include?(GAMES.fetch(@gen1_game.to_sym)) &&
        %w[pokegold pokecrystal].include?(GAMES.fetch(@gen2_game.to_sym))

      @by_gen1 = gen1.fetch(:pokemon).to_h { |mon| [mon.fetch(:id), mon] }
      @by_gen2 = gen2.fetch(:pokemon).to_h { |mon| [mon.fetch(:id), mon] }
      @by_dex = @by_gen2.values.to_h { |mon| [mon.fetch(:dex_number), mon] }
      @mail = gen2.fetch(:mail_items)
      @catch_rate_items = gen2.fetch(:catch_rate_items).to_h { |rate, item| [rate.to_s.to_i, item] }
      @gen1_codec = RecordCodec.new(game: @gen1_game, kind: :party)
      @gen2_codec = RecordCodec.new(game: @gen2_game, kind: :party)
    end

    def restrictions(fields, roster_species: nil)
      [].tap do |issues|
        species = fields.fetch(:species)
        roster_species ||= species
        unless species.between?(1, 151) && roster_species.is_a?(Integer) && roster_species.between?(1, 151)
          issues << :species
        end
        issues << :moves if fields.fetch(:moves).any? { |move| move > 165 }
        issues << :mail if @mail.include?(fields.fetch(:item))
      end
    end

    def party_restrictions(records, roster: nil)
      records.each_with_index.filter_map do |record, index|
        issues = restrictions(@gen2_codec.decode(record), roster_species: roster&.fetch(index))
        { slot: index, issues: issues } unless issues.empty?
      end
    end

    def to_gen1(record, roster_species: nil)
      fields = @gen2_codec.decode(record)
      issues = restrictions(fields, roster_species: roster_species)
      raise ArgumentError, "Time Capsule restrictions: #{issues.join(', ')}" unless issues.empty?

      species = @by_gen2.fetch(fields.fetch(:species))
      type1, type2 = species.fetch(:types)
      type2 = type1 if [81, 82].include?(fields.fetch(:species))
      special = Stats.derive({ special: species.fetch(:gen1_special) }, fields).fetch(:special)
      converted = fields.merge(
        species: species.fetch(:gen1_id), box_level: 0, type1: type1, type2: type2,
        catch_rate: fields.fetch(:item), special: special
      )
      Result.new(original: record.b, converted: @gen1_codec.encode(converted),
                 warnings: %i[held_item_becomes_catch_rate special_recalculated gen2_metadata_dropped])
    end

    def to_gen2(record)
      fields = @gen1_codec.decode(record)
      source = @by_gen1[fields.fetch(:species)]
      raise ArgumentError, "Unmapped Gen I species" unless source

      species = @by_dex.fetch(source.fetch(:dex_number))
      rate = fields.fetch(:catch_rate)
      base_stats = species.fetch(:base_stats).slice(:special_attack, :special_defense)
      caught_field = @gen2_game.to_sym == :crystal ? :caught_data : :reserved_box
      converted = fields.merge(
        species: species.fetch(:id), item: @catch_rate_items.fetch(rate, rate),
        happiness: 70, pokerus: 0, caught_field => 0, reserved_party: 0,
        **Stats.derive(base_stats, fields)
      )
      Result.new(original: record.b, converted: @gen2_codec.encode(converted),
                 warnings: %i[catch_rate_becomes_held_item split_special_recalculated gen1_types_dropped])
    end
  end
end
