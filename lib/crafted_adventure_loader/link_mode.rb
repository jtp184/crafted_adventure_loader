module CraftedAdventureLoader
  class LinkMode
    attr_reader :handheld, :appliance

    def initialize(handheld:, appliance:)
      @handheld = handheld.to_sym
      @appliance = appliance.to_sym
      @handheld_gen1 = GAMES.fetch(@handheld) == "pokered"
      @appliance_gen1 = GAMES.fetch(@appliance) == "pokered"
    end

    def conversion? = @handheld_gen1 != @appliance_gen1
    def gen1_wire? = @handheld_gen1 || @appliance_gen1
    def handheld_room = !@handheld_gen1 && @appliance_gen1 ? :time_capsule : :trade_center
    def wire_game_for(game)
      return game unless conversion?

      @handheld_gen1 ? handheld : appliance
    end

    def action_prefix = gen1_wire? ? 0x60 : 0x70

    def self.matrix
      GAMES.keys.product(GAMES.keys).map { |handheld, appliance| new(handheld: handheld, appliance: appliance) }
    end
  end
end
