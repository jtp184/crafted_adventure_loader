module CraftedAdventureLoader
  class GameData
    def initialize(source, gen1:)
      @source = source
      @gen1 = gen1
    end

    def import
      types = constants("type")
      items = constants("item")
      {
        pokemon: pokemon(types),
        moves: moves,
        items: rows("data/items/names.asm", "li").each_with_index.map do |row, index|
          { id: (index + 1) & 0xff, name: row.fetch(0).delete_prefix('"').delete_suffix('"') }
        end,
        item_ids: items,
        evolutions_and_moves: evolutions_and_moves,
        catch_rate_items: @gen1 ? {} : catch_rate_items(items),
        mail_items: @gen1 ? [] : rows("data/items/mail_items.asm", "db").flatten
                                       .take_while { |name| name != "-1" }.map { |name| items.fetch(name) }
      }
    end

    private

    def read(path)
      File.read(File.join(@source, path), encoding: "UTF-8")
    end

    def rows(path, directive)
      read(path).scan(/^\s*#{directive}\s+([^;\n]+)/i).map do |(args)|
        args.strip.split(/,\s*/)
      end
    end

    def constants(kind)
      index = 0
      read("constants/#{kind}_constants.asm").each_line.with_object({}) do |line, result|
        case line
        when /^\s*const_def\b\s*([^;\s]*)/
          index = $1.empty? ? 0 : number($1)
        when /^\s*const_next\s+([^;\s]+)/
          index = number($1)
        when /^\s*const_skip\b/
          index += 1
        when /^\s*const\s+(\w+)/
          result[$1] = index
          index += 1
        end
      end
    end

    def number(value)
      value.start_with?("$") ? Integer(value.delete_prefix("$"), 16) : Integer(value, 10)
    end

    def pokemon(types)
      base_paths = read("data/pokemon/base_stats.asm").scan(/INCLUDE "([^"]+\/base_stats\/[^"]+)"/).flatten
      base_paths << "data/pokemon/base_stats/mew.asm" if @gen1
      dex_symbols = base_paths.map { |path| rows(path, "db").first.first.delete_prefix("DEX_") }
      gen1_order_source = @gen1 ? "dex_order" : "gen1_order"
      gen1_order = rows("data/pokemon/#{gen1_order_source}.asm", "db").flatten
                   .map { |symbol| symbol.delete_prefix("DEX_") }
      pointer_path = @gen1 ? "evos_moves" : "evos_attacks_pointers"
      evolution_pointers = rows("data/pokemon/#{pointer_path}.asm", "dw").flatten
      specials = @gen1 ? [] : rows("data/pokemon/gen1_base_special.asm", "db").flatten.map { |value| number(value) }
      base_paths.each_with_index.map do |path, index|
        symbol = dex_symbols.fetch(index)
        table = rows(path, "db")
        stat_names = %i[hp attack defense speed]
        stat_names += @gen1 ? [:special] : %i[special_attack special_defense]
        stats = stat_names.zip(table.fetch(1).map { |value| number(value) }).to_h
        picture = @gen1 ? "gfx/pokemon/front/#{File.basename(path, '.asm')}.png" :
                          File.join("gfx/pokemon", File.basename(path, ".asm"), "front.png")
        red_index = gen1_order.index(symbol)
        {
          dex_number: index + 1, symbol: symbol, gen1_id: red_index && red_index + 1,
          id: @gen1 ? red_index + 1 : index + 1,
          base_stats: stats, types: table.fetch(2).map { |name| types.fetch(name) },
          catch_rate: number(table.fetch(3).first), base_experience: number(table.fetch(4).first),
          gen1_special: @gen1 ? stats.fetch(:special) : specials[index],
          evolution_table: evolution_pointers.fetch(@gen1 ? red_index : index),
          tmhm: read(path).gsub(/\\\s*\n/, " ").scan(/^\s*tmhm\s+([^;\n]+)/).flatten
                          .flat_map { |line| line.strip.split(/,\s*/) },
          front_sprite_path: picture
        }
      end
    end

    def moves
      names = rows("data/moves/names.asm", "li").flatten
      rows("data/moves/moves.asm", "move").each_with_index.filter_map do |row, index|
        next if row.first.start_with?("\\")

        symbol, effect, power, type, accuracy, pp, chance = row
        { id: index + 1, symbol: symbol, name: names[index]&.delete_prefix('"')&.delete_suffix('"'),
          effect: effect, power: number(power), type: type, accuracy: number(accuracy),
          pp: number(pp), effect_chance: chance && number(chance) }
      end
    end

    def evolutions_and_moves
      path = @gen1 ? "evos_moves" : "evos_attacks"
      suffix = @gen1 ? "EvosMoves" : "EvosAttacks"
      read("data/pokemon/#{path}.asm").split(/^(\w+#{suffix}):[:]?\s*$/)
          .drop(1).each_slice(2).to_h do |label, body|
        entries = body.scan(/^\s*db\s+([^;\n]+)/).flatten.map { |line| line.strip.split(/,\s*/) }
        evolutions = entries.take_while { |row| row != ["0"] }
        learnset = entries.drop(evolutions.size + 1).take_while { |row| row != ["0"] }
        [label, { evolutions: evolutions, learnset: learnset.map { |level, move| [number(level), move] } }]
      end
    end

    def catch_rate_items(items)
      rows("data/items/catch_rate_items.asm", "db").take_while { |row| row.size == 2 }.to_h do |rate, item|
        [rate == "-1" ? 255 : items.fetch(rate), items.fetch(item)]
      end
    end
  end
end
