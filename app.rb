require "fileutils"
require "sinatra/base"
require_relative "lib/crafted_adventure_loader"
require_relative "lib/crafted_adventure_loader/trade_store"
require_relative "lib/crafted_adventure_loader/network_setup"
require_relative "lib/crafted_adventure_loader/sprite_library"

module CraftedAdventureLoader
  class Portal < Sinatra::Base
    set :root, __dir__
    set :database_path, ENV.fetch("CRAFTED_ADVENTURE_DB", File.join(__dir__, "local/trades.sqlite3"))
    set :simulation, ENV["CRAFTED_ADVENTURE_SIMULATION"] == "1"
    set :catalog_path, ENV.fetch("CRAFTED_ADVENTURE_CATALOGS", File.join(__dir__, "local/catalogs"))
    set :sprites, SpriteLibrary.new(ENV.fetch("PRET_ROOT", Catalog::DEFAULT_PRET_ROOT))
    set :network_setup, ENV["CRAFTED_ADVENTURE_WIFI_INTERFACE"] &&
                        NetworkSetup.new(interface: ENV.fetch("CRAFTED_ADVENTURE_WIFI_INTERFACE"))
    set :network_password, ENV["CRAFTED_ADVENTURE_NETWORK_PASSWORD"]

    configure do
      FileUtils.mkdir_p(File.dirname(settings.database_path))
      store = TradeStore.new(settings.database_path)
      begin
        store.recover!
      ensure
        store.close
      end
    end

    helpers do
      def database
        @database ||= TradeStore.new(settings.database_path, catalog: method(:required_catalog),
                                    evolution_catalog: method(:catalog))
      end

      def h(value) = Rack::Utils.escape_html(value.to_s)
      def session_id = Integer(params.fetch("id"), 10)
      def revision = Integer(params.fetch("revision"), 10)

      def party_input(field)
        JSON.parse(params.fetch(field), symbolize_names: true)
      end

      def catalog(game)
        game = game.to_sym
        GAMES.fetch(game)
        @catalogs ||= {}
        @catalogs[game] ||= begin
          path = File.join(settings.catalog_path, "#{game}.json")
          if File.file?(path)
            JSON.parse(File.read(path), symbolize_names: true)
          end
        end
      end

      def required_catalog(game)
        catalog(game) || raise(TradeStore::Conflict, "Import the #{game} catalog before a Time Capsule trade")
      end

      def authorize_network!
        halt 404 unless settings.network_setup && settings.network_password && !settings.network_password.empty?

        auth = Rack::Auth::Basic::Request.new(request.env)
        if auth.provided? && auth.basic? && auth.credentials.first == "admin" &&
           Rack::Utils.secure_compare(auth.credentials.last, settings.network_password)
          return
        end

        headers "WWW-Authenticate" => 'Basic realm="Network setup"'
        halt 401, "Network setup authentication required"
      end

      def member_species(member, game)
        species = member.fetch(:record)[0, 2].to_i(16)
        catalog(game)&.fetch(:pokemon)&.find { |entry| entry[:id] == species }
      end

      def member_icon(member, game)
        pokemon = member_species(member, game)
        settings.sprites.icon(pokemon) if pokemon
      end

      def member_portrait(member, game)
        pokemon = member_species(member, game)
        return unless pokemon

        settings.sprites.portrait(game, pokemon) || settings.sprites.icon(pokemon)
      end

      def member_details(member, game)
        fields = RecordCodec.new(game: game, kind: :party).decode([member.fetch(:record)].pack("H*"))
        data = catalog(game)
        species = data&.fetch(:species)&.find { |entry| entry[:id] == fields[:species] }&.fetch(:name)
        species ||= "Species #{fields[:species]}"
        nickname = if data
                     NameCodec.new(data.fetch(:charmap)).decode([member.fetch(:nickname)].pack("H*")).fetch(:text)
                   end
        { species: species, nickname: nickname, level: fields[:level] }
      end

      def record_summary(member, game = nil)
        species = member.fetch(:record)[0, 2].to_i(16)
        data = game && catalog(game)
        return "Species #{species} · OT #{member.fetch(:ot)}" unless data

        name = data.fetch(:species).find { |entry| entry[:id] == species }&.fetch(:name)
        names = NameCodec.new(data.fetch(:charmap))
        ot = names.decode([member.fetch(:ot)].pack("H*")).fetch(:text)
        nickname = names.decode([member.fetch(:nickname)].pack("H*")).fetch(:text)
        fields = RecordCodec.new(game: game, kind: :party).decode([member.fetch(:record)].pack("H*"))
        "#{nickname.empty? ? name : nickname} · Lv. #{fields[:level]} · OT #{ot} (#{fields[:ot_id]})"
      end
    end

    after do
      @database&.close
    end

    error ArgumentError, JSON::ParserError do
      status 422
      h(env.fetch("sinatra.error").message)
    end

    error KeyError do
      status 404
      h(env.fetch("sinatra.error").message)
    end

    error TradeStore::Conflict do
      status 409
      h(env.fetch("sinatra.error").message)
    end

    error NetworkSetup::Error do
      status 503
      h(env.fetch("sinatra.error").message)
    end

    before "/network*" do
      authorize_network!
      if request.post? && request.env["HTTP_ORIGIN"] != request.base_url
        halt 403, "Open network setup in the portal to submit changes"
      end
    end

    get "/network" do
      @pending = settings.network_setup.pending?
      erb :network
    end

    post "/network/switch" do
      settings.network_setup.switch(mode: params.fetch("mode"), ssid: params.fetch("ssid"),
                                    password: params.fetch("password"))
      redirect "/network", 303
    end

    post "/network/confirm" do
      settings.network_setup.confirm
      redirect "/network", 303
    end

    get "/sprites/*" do |asset|
      path = settings.sprites.file(asset)
      halt 404 unless path

      send_file path, type: "image/png"
    end

    get "/" do
      @trainers = database.trainers
      @teams = database.teams
      @sessions = database.sessions
      @collection = database.collection
      erb :index
    end

    post "/trainers" do
      database.save_trainer(name: params.fetch("name"), trainer_id: Integer(params.fetch("trainer_id"), 10),
                            sprite: params.fetch("sprite"))
      redirect "/", 303
    end

    get "/pokemon/:game" do
      @game = params.fetch("game")
      @catalog = catalog(@game)
      halt 404, "Import the local catalogs to use derived defaults" unless @catalog

      erb :pokemon
    end

    post "/pokemon/:game/defaults" do
      data = catalog(params.fetch("game"))
      halt 404, "Import the local catalogs to use derived defaults" unless data

      builder = PartyBuilder.new(data)
      fields = builder.defaults(species: Integer(params.fetch("species"), 10),
                                level: Integer(params.fetch("level"), 10),
                                trainer_id: Integer(params.fetch("trainer_id"), 10),
                                shiny: params["shiny"] == "1")
      content_type :json
      JSON.generate(fields)
    end

    post "/pokemon/:game/encode" do
      data = catalog(params.fetch("game"))
      halt 404, "Import the local catalogs to use derived defaults" unless data

      content_type :json
      JSON.generate(PartyBuilder.new(data).member(party_input("fields"),
                                               ot: params.fetch("ot"), nickname: params.fetch("nickname")))
    end

    post "/teams" do
      database.save_team(name: params.fetch("name"), game: params.fetch("game"), party: party_input("party"))
      redirect "/", 303
    end

    post "/teams/from-collection" do
      ids = Array(params["members"]).map { |value| Integer(value, 10) }
      database.save_box_team(name: params.fetch("name"), game: params.fetch("game"), ids: ids)
      redirect "/", 303
    end

    post "/sessions" do
      id = database.start_session(trainer_id: Integer(params.fetch("trainer"), 10),
                                  team_id: Integer(params.fetch("team"), 10), remote_game: params.fetch("remote_game"))
      redirect "/sessions/#{id}", 303
    end

    get "/sessions/:id" do
      @trade = database.session(session_id)
      erb :session
    end

    post "/sessions/:id/:action" do
      case params.fetch("action")
      when "offer"
        halt 404 unless settings.simulation
        database.propose(session_id, revision: revision, outgoing_slot: Integer(params.fetch("slot"), 10),
                         peer_slot: Integer(params.fetch("peer_slot"), 10), peer_party: party_input("peer_party"))
      when "live-offer"
        database.propose(session_id, revision: revision, outgoing_slot: Integer(params.fetch("slot"), 10),
                         peer_slot: Integer(params.fetch("peer_slot"), 10), live: true)
      when "replay-offer"
        database.propose(session_id, revision: revision, outgoing_slot: Integer(params.fetch("slot"), 10),
                         peer_slot: Integer(params.fetch("peer_slot"), 10))
      when "replay-complete"
        database.complete(session_id, trade_number: Integer(params.fetch("trade_number"), 10), replay_only: true)
      when "live-move"
        choice = params.fetch("replacement")
        database.choose_live_move(session_id, revision: revision,
                                  replacement: choice == "skip" ? nil : Integer(choice, 10))
      when "move"
        slot = Integer(params.fetch("party_slot"), 10)
        choice = params.fetch("replacement")
        database.resolve_move(session_id, revision: revision, party_slot: slot,
                              replacement: choice == "skip" ? nil : Integer(choice, 10))
      when "cancel" then database.cancel(session_id, revision: revision)
      when "confirm" then database.confirm(session_id, revision: revision)
      when "complete"
        halt 404 unless settings.simulation
        database.complete(session_id, trade_number: Integer(params.fetch("trade_number"), 10))
      when "disconnect" then database.disconnect(session_id, revision: revision)
      when "reconcile"
        database.resolve(session_id, revision: revision, completed: params.fetch("outcome") == "completed")
      when "save"
        database.save_final_team(session_id, name: params.fetch("name"))
        redirect "/", 303
      else halt 404
      end
      redirect "/sessions/#{session_id}", 303
    end
  end
end
