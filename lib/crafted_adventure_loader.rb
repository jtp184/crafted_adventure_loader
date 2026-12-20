module CraftedAdventureLoader
  GAMES = {
    red: "pokered", blue: "pokered",
    gold: "pokegold", silver: "pokegold", crystal: "pokecrystal"
  }.freeze
end

require_relative "crafted_adventure_loader/catalog"
require_relative "crafted_adventure_loader/record_codec"
require_relative "crafted_adventure_loader/name_codec"
