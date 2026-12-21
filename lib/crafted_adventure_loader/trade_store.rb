require "json"
require "sqlite3"

module CraftedAdventureLoader
  class TradeStore
    Conflict = Class.new(StandardError)

    def initialize(path, catalog: Catalog.method(:import), evolution_catalog: nil)
      @catalog = catalog
      @evolution_catalog = evolution_catalog
      @db = SQLite3::Database.new(path)
      @db.busy_timeout = 5000
      @db.execute_batch(<<~SQL)
        PRAGMA foreign_keys = ON;
        PRAGMA journal_mode = WAL;
        CREATE TABLE IF NOT EXISTS trainers (
          id INTEGER PRIMARY KEY, data TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS teams (
          id INTEGER PRIMARY KEY, data TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS sessions (
          id INTEGER PRIMARY KEY, data TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS receipts (
          session_id INTEGER NOT NULL REFERENCES sessions(id),
          trade_number INTEGER NOT NULL,
          pokemon TEXT NOT NULL,
          PRIMARY KEY(session_id, trade_number)
        );
        CREATE TABLE IF NOT EXISTS collection (
          id INTEGER PRIMARY KEY,
          session_id INTEGER REFERENCES sessions(id),
          slot INTEGER,
          pokemon TEXT NOT NULL,
          UNIQUE(session_id, slot)
        );
      SQL
    end

    def close
      @db.close
    end

    def save_trainer(name:, trainer_id:, sprite:)
      unless name.is_a?(String) && !name.empty? && trainer_id.is_a?(Integer) &&
             trainer_id.between?(0, 65535) && sprite.is_a?(String)
        raise ArgumentError, "Invalid trainer profile"
      end

      insert("trainers", name: name, trainer_id: trainer_id, sprite: sprite)
    end

    def save_team(name:, game:, party:)
      validate_party(game, party)
      raise ArgumentError, "Team name is required" unless name.is_a?(String) && !name.empty?

      insert("teams", name: name, game: game, party: party)
    end

    def trainers = list("trainers")
    def teams = list("teams")
    def sessions = list("sessions")

    def history(id)
      @db.execute("SELECT trade_number, pokemon FROM receipts WHERE session_id = ? ORDER BY trade_number", id)
         .map { |number, pokemon| { trade_number: number, pokemon: parse(pokemon) } }
    end

    def collection
      @db.execute(<<~SQL).map do |id, game, pokemon|
        SELECT collection.id, json_extract(sessions.data, '$.game'), collection.pokemon
        FROM collection JOIN sessions ON sessions.id = collection.session_id
        ORDER BY collection.id
      SQL
        { id: id, game: game, pokemon: parse(pokemon) }
      end
    end

    def save_box_team(name:, game:, ids:)
      entries = collection.to_h { |entry| [entry.fetch(:id), entry] }
      unless ids.uniq == ids
        raise ArgumentError, "Select each collection entry at most once"
      end

      party = ids.map do |id|
        entry = entries.fetch(id)
        raise ArgumentError, "Collection entry belongs to a different game" unless entry.fetch(:game) == game

        entry.fetch(:pokemon)
      end
      save_team(name: name, game: game, party: party)
    end

    def session(id) = find("sessions", id)

    def start_session(trainer_id:, team_id:, remote_game:)
      trainer = find("trainers", trainer_id)
      team = find("teams", team_id)
      GAMES.fetch(remote_game.to_sym)
      gen1 = ->(game) { GAMES.fetch(game.to_sym) == "pokered" }
      room = gen1.call(team[:game]) == gen1.call(remote_game) ? "trade_center" : "time_capsule"
      insert("sessions", trainer: trainer, game: team[:game], remote_game: remote_game,
             room: room, party: team[:party], phase: "ready", revision: 0, trade_number: 0)
    end

    def attach_replay_peer(id, revision:, peer:)
      update(id, revision, "ready") do |state|
        remote = state.fetch(:remote_game)
        mode = LinkMode.new(handheld: remote, appliance: state.fetch(:game))
        game = peer.fetch(:game, remote)
        unless game == remote || game == mode.wire_game_for(mode.handheld).to_s
          raise ArgumentError, "Capture format does not match the peer game"
        end

        validate_party(game, peer.fetch(:members))
        state.merge(replay_peer: peer)
      end
    end

    def propose(id, revision:, outgoing_slot:, peer_slot:, peer_party: nil)
      update(id, revision, "ready") do |state|
        if state.fetch(:party).any? { |member| member[:pending_moves]&.any? }
          raise Conflict, "Resolve the pending move choices before the next offer"
        end

        replay = peer_party.nil?
        peer_game = state.fetch(:remote_game)
        if replay
          snapshot = state[:replay_peer] || raise(Conflict, "No emulator capture is attached")
          peer_party = snapshot.fetch(:members)
          peer_game = snapshot.fetch(:game, peer_game)
        end
        validate_party(peer_game, peer_party)
        unless outgoing_slot.is_a?(Integer) && outgoing_slot.between?(0, state[:party].length - 1) &&
               peer_slot.is_a?(Integer) && peer_slot.between?(0, peer_party.length - 1)
          raise ArgumentError, "Invalid trade slot"
        end

        incoming = peer_party.fetch(peer_slot)
        warnings = []
        if state[:room] == "time_capsule"
          incoming, warnings = convert_offer(state, peer_game, peer_party, incoming)
        end

        state.merge(phase: "offered", peer_party: peer_party, warnings: warnings,
                    outgoing_slot: outgoing_slot, incoming: incoming, replay_offer: replay)
      end
    end

    def resolve_move(id, revision:, party_slot:, replacement:)
      update(id, revision, "ready", "closed") do |state|
        party = state.fetch(:party)
        unless party_slot.is_a?(Integer) && party_slot.between?(0, party.length - 1)
          raise ArgumentError, "Invalid party slot"
        end

        member = party.fetch(party_slot)
        moves = member.fetch(:pending_moves, [])
        raise Conflict, "This Pokémon has no pending move choice" if moves.empty?

        codec = RecordCodec.new(game: state.fetch(:game), kind: :party)
        fields = codec.decode([member.fetch(:record)].pack("H*"))
        if replacement
          unless replacement.is_a?(Integer) && replacement.between?(0, 3)
            raise ArgumentError, "Invalid move slot"
          end

          move = moves.first
          fields[:moves][replacement] = move.fetch(:id)
          fields[:pp][replacement] = { remaining: move.fetch(:pp), ups: 0 }
        end
        remaining = moves.drop(1).reject { |move| fields.fetch(:moves).include?(move.fetch(:id)) }
        updated = member.except(:pending_moves).merge(record: codec.encode(fields).unpack1("H*"))
        updated[:pending_moves] = remaining unless remaining.empty?
        party[party_slot] = updated
        if state.fetch(:phase) == "closed"
          @db.execute("UPDATE collection SET pokemon = ? WHERE session_id = ? AND slot = ?",
                      [JSON.generate(updated), id, party_slot])
        end
        state.merge(party: party)
      end
    end

    def cancel(id, revision:)
      update(id, revision, "offered") { |state| clear_offer(state, "ready") }
    end

    def confirm(id, revision:)
      update(id, revision, "offered") { |state| state.merge(phase: "confirmed") }
    end

    def complete(id, trade_number:, replay_only: false)
      @db.transaction(:immediate) do
        state = session(id)
        recorded = @db.get_first_value(
          "SELECT 1 FROM receipts WHERE session_id = ? AND trade_number = ?", [id, trade_number]
        )
        next state if recorded

        unless %w[confirmed uncertain].include?(state[:phase]) && trade_number == state[:trade_number] + 1 &&
               (!replay_only || state[:replay_offer])
          raise Conflict, "Completion does not match the pending trade"
        end

        incoming = state.fetch(:incoming)
        outgoing_slot = state.fetch(:outgoing_slot)
        party = state.fetch(:party).dup
        party.delete_at(outgoing_slot)
        catalog = @evolution_catalog&.call(state.fetch(:game))
        party << (catalog ? TradeEvolution.new(catalog).apply(incoming, room: state.fetch(:room)) : incoming)
        @db.execute("INSERT INTO receipts VALUES (?, ?, ?)", [id, trade_number, JSON.generate(incoming)])
        closing = state[:phase] == "uncertain"
        result = clear_offer(state.except(:replay_peer), closing ? "closed" : "ready").merge(
          party: party, trade_number: trade_number, revision: state[:revision] + 1
        )
        archive_party(id, result) if closing
        persist(id, result)
      end
    end

    def disconnect(id, revision:)
      update(id, revision, "ready", "offered", "confirmed") do |state|
        if state[:phase] == "confirmed"
          state.merge(phase: "uncertain")
        else
          archive_party(id, state)
          clear_offer(state.except(:replay_peer), "closed")
        end
      end
    end

    def resolve(id, revision:, completed:)
      state = session(id)
      unless state[:phase] == "uncertain" && state[:revision] == revision
        raise Conflict, "Session is no longer awaiting reconciliation"
      end

      if completed
        complete(id, trade_number: state[:trade_number] + 1)
      else
        update(id, revision, "uncertain") do |entry|
          archive_party(id, entry)
          clear_offer(entry.except(:replay_peer), "closed")
        end
      end
    end

    def recover!
      @db.transaction(:immediate) do
        sessions.each do |state|
          id = state.fetch(:id)
          case state[:phase]
          when "confirmed"
            persist(id, state.merge(phase: "uncertain", revision: state[:revision] + 1))
          when "offered"
            persist(id, clear_offer(state, "ready").merge(revision: state[:revision] + 1))
          end
        end
      end
    end

    def save_final_team(id, name:)
      state = session(id)
      raise Conflict, "Close the session before saving its final party" unless state[:phase] == "closed"

      save_team(name: name, game: state[:game], party: state[:party])
    end

    private

    def archive_party(id, state)
      state.fetch(:party).each_with_index do |pokemon, slot|
        @db.execute("INSERT INTO collection(session_id, slot, pokemon) VALUES (?, ?, ?)",
                    [id, slot, JSON.generate(pokemon)])
      end
    end

    def validate_party(game, party)
      unless party.is_a?(Array) && party.length.between?(1, 6)
        raise ArgumentError, "Expected one to six Pokémon"
      end

      codec = RecordCodec.new(game: game, kind: :party)
      party.each do |member|
        { record: codec.length, ot: NameCodec::LENGTH, nickname: NameCodec::LENGTH }.each do |field, length|
          value = member.fetch(field)
          unless value.is_a?(String) && value.match?(/\A[0-9a-f]{#{length * 2}}\z/i)
            raise ArgumentError, "Expected #{length} hex-encoded bytes for #{field}"
          end
        end
      end
    end

    def convert_offer(state, peer_game, peer_party, incoming)
      games = [state.fetch(:game), state.fetch(:remote_game)]
      red_game, johto_game = games.partition { |game| GAMES.fetch(game.to_sym) == "pokered" }.map(&:first)
      receiving_gen1 = state.fetch(:game) == red_game
      # A Gen II peer's capture has already been converted by its ROM.
      return [incoming, []] if receiving_gen1 && peer_game == red_game

      capsule = TimeCapsule.new(gen1: @catalog.call(red_game), gen2: @catalog.call(johto_game))
      gen2_party = receiving_gen1 ? peer_party : state.fetch(:party)
      issues = capsule.party_restrictions(gen2_party.map { |member| [member.fetch(:record)].pack("H*") })
      unless issues.empty?
        description = issues.map { |entry| "slot #{entry[:slot] + 1}: #{entry[:issues].join(', ')}" }
        raise Conflict, "Time Capsule restrictions in #{description.join(' and ')}"
      end

      original = incoming.fetch(:record)
      raw = [original].pack("H*")
      result = receiving_gen1 ? capsule.to_gen1(raw) : capsule.to_gen2(raw)
      converted = incoming.merge(record: result.converted.unpack1("H*"), original_record: original,
                                 original_game: state.fetch(:remote_game))
      converted[:species] = result.converted.getbyte(0) if converted.key?(:species)
      [converted, result.warnings]
    end

    def clear_offer(state, phase)
      state.reject { |key, _| %i[outgoing_slot incoming peer_party warnings replay_offer].include?(key) }.merge(phase: phase)
    end

    def update(id, revision, *phases)
      @db.transaction(:immediate) do
        state = session(id)
        unless state[:revision] == revision && phases.include?(state[:phase])
          raise Conflict, "Stale revision or invalid trade phase"
        end

        persist(id, yield(state).merge(revision: revision + 1))
      end
    end

    def persist(id, state)
      @db.execute("UPDATE sessions SET data = ? WHERE id = ?", [JSON.generate(state.except(:id)), id])
      state
    end

    def parse(text) = JSON.parse(text, symbolize_names: true)

    def insert(table, data)
      row = @db.get_first_row("INSERT INTO #{table}(data) VALUES (?) RETURNING id", JSON.generate(data))
      row.fetch(0)
    end

    def find(table, id)
      data = @db.get_first_value("SELECT data FROM #{table} WHERE id = ?", id)
      raise KeyError, "Unknown #{table} ID #{id}" unless data

      parse(data).merge(id: Integer(id))
    end

    def list(table)
      @db.execute("SELECT id, data FROM #{table} ORDER BY id").map do |id, data|
        parse(data).merge(id: id)
      end
    end
  end
end
