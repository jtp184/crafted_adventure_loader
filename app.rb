require "fileutils"
require "sinatra/base"
require_relative "lib/crafted_adventure_loader"
require_relative "lib/crafted_adventure_loader/trade_store"

module CraftedAdventureLoader
  class Portal < Sinatra::Base
    set :root, __dir__
    set :database_path, ENV.fetch("CRAFTED_ADVENTURE_DB", File.join(__dir__, "local/trades.sqlite3"))
    set :simulation, ENV["CRAFTED_ADVENTURE_SIMULATION"] == "1"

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
        @database ||= TradeStore.new(settings.database_path)
      end

      def h(value) = Rack::Utils.escape_html(value.to_s)
      def session_id = Integer(params.fetch("id"), 10)
      def revision = Integer(params.fetch("revision"), 10)

      def party_input(field)
        JSON.parse(params.fetch(field), symbolize_names: true)
      end

      def record_summary(member)
        "Species #{member.fetch(:record)[0, 2].to_i(16)} · OT #{member.fetch(:ot)}"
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

    post "/teams" do
      database.save_team(name: params.fetch("name"), game: params.fetch("game"), party: party_input("party"))
      redirect "/", 303
    end

    post "/sessions" do
      id = database.start_session(trainer_id: Integer(params.fetch("trainer"), 10),
                                  team_id: Integer(params.fetch("team"), 10), remote_game: params.fetch("remote_game"))
      redirect "/sessions/#{id}", 303
    end

    get "/sessions/:id" do
      @trade = database.session(session_id)
      @receipts = database.history(session_id)
      erb :session
    end

    post "/sessions/:id/:action" do
      case params.fetch("action")
      when "offer"
        halt 404 unless settings.simulation
        database.propose(session_id, revision: revision, outgoing_slot: Integer(params.fetch("slot"), 10),
                         peer_slot: Integer(params.fetch("peer_slot"), 10), peer_party: party_input("peer_party"))
      when "cancel" then database.cancel(session_id, revision: revision)
      when "confirm" then database.confirm(session_id, revision: revision)
      when "complete"
        halt 404 unless settings.simulation
        database.complete(session_id, trade_number: Integer(params.fetch("trade_number"), 10))
      when "disconnect" then database.disconnect(session_id, revision: revision)
      when "reconcile"
        database.resolve(session_id, revision: revision, completed: params.fetch("outcome") == "completed")
      when "save" then database.save_final_team(session_id, name: params.fetch("name"))
      else halt 404
      end
      redirect "/sessions/#{session_id}", 303
    end
  end
end
