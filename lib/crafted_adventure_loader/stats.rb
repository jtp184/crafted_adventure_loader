module CraftedAdventureLoader
  module Stats
    SHINY_ATTACK_DVS = [2, 3, 6, 7, 10, 11, 14, 15].freeze

    def self.shiny?(dvs)
      SHINY_ATTACK_DVS.include?(dvs.first) && dvs.drop(1) == [10, 10, 10]
    end

    def self.shiny_dvs(attack: 10)
      raise ArgumentError, "Invalid shiny Attack DV" unless SHINY_ATTACK_DVS.include?(attack)

      [attack, 10, 10, 10]
    end

    def self.derive(base_stats, fields)
      dvs = fields.fetch(:dvs)
      hp_dv = dvs.reduce(0) { |value, dv| (value << 1) | (dv & 1) }
      modifiers = %i[hp attack defense speed special].zip([hp_dv, *dvs]).to_h
      level = fields.fetch(:level)
      base_stats.to_h do |stat, base|
        group = %i[special_attack special_defense].include?(stat) ? :special : stat
        experience = fields.fetch(:"#{group}_exp", 0)
        root = Integer.sqrt(experience)
        root += 1 if root * root < experience
        term = [root, 255].min / 4
        bonus = stat == :hp ? level + 10 : 5
        value = ((base + modifiers.fetch(group)) * 2 + term) * level / 100 + bonus
        [stat == :hp ? :max_hp : stat, [value, 999].min]
      end
    end
  end
end
