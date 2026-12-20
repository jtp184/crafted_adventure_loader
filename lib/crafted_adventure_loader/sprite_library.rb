module CraftedAdventureLoader
  class SpriteLibrary
    # Public URLs can only reference these PNGs inside a configured pret checkout.
    ASSET_PATH = %r{\A(?:
      pokered/gfx/(?:player/red|pokemon/front/(?:[a-z0-9_]+|mr\.mime)) |
      pokegold/gfx/pokemon/[a-z0-9_]+/front(?:_gold|_silver)? |
      pokecrystal/gfx/(?:player/chris|icons/[a-z0-9_]+|pokemon/[a-z0-9_]+/front)
    )\.png\z}x

    def initialize(root)
      @root = root
      menu_icons = File.join(root, "pokecrystal/data/pokemon/menu_icons.asm")
      @icons = if File.file?(menu_icons)
                 File.read(menu_icons).scan(/^\s*db ICON_(\w+)\s*;\s*(\w+)/).to_h do |icon, species|
                   [species.delete("_"), icon.downcase]
                 end
               else
                 {}
               end
    end

    def file(asset)
      return unless ASSET_PATH.match?(asset)

      path = File.join(@root, asset)
      path if File.file?(path)
    end

    def portrait(game, pokemon)
      path = pokemon[:front_sprite_path]
      return unless path

      checkout = GAMES.fetch(game.to_sym)
      candidates = [path]
      if checkout == "pokegold"
        candidates.unshift(path.sub(/front\.png\z/, "front_#{game}.png"))
      end
      case pokemon[:symbol]
      when "UNOWN" then candidates << "gfx/pokemon/unown_a/front.png"
      when "MR_MIME" then candidates << "gfx/pokemon/front/mr.mime.png" if checkout == "pokered"
      end
      candidates.each do |candidate|
        url = url_for("#{checkout}/#{candidate}")
        return url if url
      end
      nil
    end

    def icon(pokemon)
      name = @icons[pokemon.fetch(:symbol).delete("_")]
      url_for("pokecrystal/gfx/icons/#{name}.png") if name
    end

    def trainer(style)
      case style
      when "classic" then url_for("pokered/gfx/player/red.png")
      when "johto" then url_for("pokecrystal/gfx/player/chris.png")
      end
    end

    private

    def url_for(asset)
      "/sprites/#{asset}" if file(asset)
    end
  end
end
