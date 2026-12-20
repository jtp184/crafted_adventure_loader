module CraftedAdventureLoader
  class TradeEvolution
    def initialize(catalog)
      @catalog = catalog
      @game = catalog.fetch(:game)
      @gen1 = GAMES.fetch(@game.to_sym) == "pokered"
      @codec = RecordCodec.new(game: @game, kind: :party)
      @names = NameCodec.new(catalog.fetch(:charmap))
      @pokemon = catalog.fetch(:pokemon)
      @items = catalog.fetch(:item_ids)
    end

    def apply(member, room:)
      record = @codec.decode([member.fetch(:record)].pack("H*"))
      species = @pokemon.find { |mon| mon.fetch(:id) == record.fetch(:species) }
      return member unless species

      rules = evolution_rules(species)
      trade = rules.fetch(:evolutions).find do |method, requirement, _|
        method == "EVOLVE_TRADE" && eligible?(record, requirement, room)
      end
      return member unless trade

      _, requirement, symbol = trade
      target = @pokemon.find { |mon| mon.fetch(:symbol) == symbol }
      stats = Stats.derive(target.fetch(:base_stats), record)
      record[:hp] = (record.fetch(:hp) + stats.fetch(:max_hp) - record.fetch(:max_hp)) & 0xffff
      record.merge!(stats, species: target.fetch(:id))
      if @gen1
        record[:type1], record[:type2] = target.fetch(:types)
      elsif requirement != "-1"
        record[:item] = 0
      end

      nickname = member.fetch(:nickname)
      raw_nickname = [nickname].pack("H*")
      if @names.decode(raw_nickname).fetch(:text) == name_for(species)
        nickname = @names.encode(name_for(target)).unpack1("H*")
      end
      pending = learn_level_moves(record, target)
      result = member.merge(record: @codec.encode(record).unpack1("H*"),
                            nickname: nickname, pre_evolution_record: member.fetch(:record))
      result[:species] = target.fetch(:id) if result.key?(:species)
      pending.empty? ? result : result.merge(pending_moves: pending)
    end

    private

    def evolution_rules(mon)
      table = @catalog.fetch(:evolutions_and_moves)
      key = mon.fetch(:evolution_table)
      table.fetch(key) { table.fetch(key.to_sym) }
    end

    def learn_level_moves(record, species)
      return [] unless species.key?(:evolution_table)

      moves = @catalog.fetch(:moves).to_h { |move| [move.fetch(:symbol), move] }
      evolution_rules(species).fetch(:learnset).filter_map do |level, symbol|
        next unless level == record.fetch(:level)

        move = moves.fetch(symbol)
        id = move.fetch(:id)
        next if record.fetch(:moves).include?(id)

        slot = record.fetch(:moves).index(0)
        if slot
          record[:moves][slot] = id
          record[:pp][slot] = { remaining: move.fetch(:pp), ups: 0 }
          next
        end
        move.slice(:id, :name, :pp)
      end
    end

    def name_for(mon)
      @catalog.fetch(:species).find { |entry| entry.fetch(:id) == mon.fetch(:id) }.fetch(:name)
    end

    def item_id(symbol)
      @items.fetch(symbol) { @items.fetch(symbol.to_sym) }
    end

    def eligible?(record, requirement, room)
      return record.fetch(:level) >= Integer(requirement, 10) if @gen1
      return false if record.fetch(:item) == item_id("EVERSTONE")
      return true if requirement == "-1"

      room != "time_capsule" && record.fetch(:item) == item_id(requirement)
    end
  end
end
