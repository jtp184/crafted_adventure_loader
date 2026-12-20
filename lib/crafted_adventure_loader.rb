module CraftedAdventureLoader
  GAMES = {
    red: "pokered", blue: "pokered",
    gold: "pokegold", silver: "pokegold", crystal: "pokecrystal"
  }.freeze
end

require_relative "crafted_adventure_loader/game_data"
require_relative "crafted_adventure_loader/catalog"
require_relative "crafted_adventure_loader/record_codec"
require_relative "crafted_adventure_loader/name_codec"
require_relative "crafted_adventure_loader/stats"
require_relative "crafted_adventure_loader/time_capsule"
require_relative "crafted_adventure_loader/party_packet"
require_relative "crafted_adventure_loader/replay"
require_relative "crafted_adventure_loader/party_builder"
require_relative "crafted_adventure_loader/trade_evolution"
require_relative "crafted_adventure_loader/link_mode"
require_relative "crafted_adventure_loader/link_exchange"
require_relative "crafted_adventure_loader/frame_replay"
