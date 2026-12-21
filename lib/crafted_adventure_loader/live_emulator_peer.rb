require "securerandom"

module CraftedAdventureLoader
  # Bridges browser choices to the linked ROM menus and journals their save results.
  class LiveEmulatorPeer
    def initialize(store:, session:, peer_team:, probe:, roots:, catalog:)
      @store = store
      @id = session.fetch(:id)
      @revision = session.fetch(:revision)
      @token = SecureRandom.uuid
      @games = session.values_at(:remote_game, :game)
      mode = LinkMode.new(handheld: @games.first, appliance: @games.last)
      unless peer_team.fetch(:game) == @games.first
        raise ArgumentError, "Peer team must use #{@games.first}"
      end
      unless session.fetch(:phase) == "ready" && !session[:replay_peer] && !session[:live_token]
        raise TradeStore::Conflict, "Start with a ready session without a peer"
      end

      trainers = [{ name: "PEER", trainer_id: 0 }, session.fetch(:trainer)]
      catalogs = @games.map { |game| catalog.call(game) }
      rosters = [peer_team.fetch(:party), session.fetch(:party)]
      validate_capsule(mode, catalogs, rosters) if mode.conversion?
      parties = rosters.each_with_index.map do |members, endpoint|
        game_catalog = catalogs.fetch(endpoint)
        trainer = trainers.fetch(endpoint)
        name = NameCodec.new(game_catalog.fetch(:charmap)).encode(trainer.fetch(:name))
        roster = members.map do |member|
          member.merge(species: member.fetch(:species) { member.fetch(:record)[0, 2].to_i(16) })
        end
        [trainer.merge(name: name), roster]
      end
      checkouts = @games.map { |game| roots.fetch(GAMES.fetch(game.to_sym)) }
      @emulator = EmulatorTrade.new(probe, @games, checkouts, reception: true, parties: parties)
    end

    def run
      @emulator.control do |commands, output|
        snapshots = {}
        previous = nil
        decision = nil
        output.each_line do |line|
          case line
          when /\A(party|save) ([12]),([0-9a-f]+)\n\z/
            snapshots[[Regexp.last_match(1), Integer(Regexp.last_match(2), 10)]] = Regexp.last_match(3)
          when "gate choose\n"
            parties = read_saved_parties(snapshots)
            snapshots.clear
            unless publish_menu(parties, previous, decision)
              commands.puts("leave")
              next
            end

            previous = parties
            offer = wait_for_phase("offered", "confirmed", "canceling")
            commands.puts(offer ? "slots #{offer.fetch(:peer_slot)} #{offer.fetch(:outgoing_slot)}" : "leave")
          when "gate decide\n"
            decision = wait_for_phase("confirmed", "canceling")
            commands.puts(decision ? (decision.fetch(:phase) == "confirmed" ? "confirm" : "cancel") : "quit")
          when /\Agate move ([12]) (\d+) ([\da-f]+) (\d+) (\d+) (\d+) (\d+)\n\z/
            endpoint, move, mask, *moves = Regexp.last_match.captures
            current = moves.map { |value| Integer(value, 10) }
            allowed = current.each_index.select { |slot| Integer(mask, 16)[slot] == 1 }
            command = ask_for_move(Integer(endpoint, 10), Integer(move, 10), current, allowed)
            commands.puts(command)
          when /\A(?:Pair did not|endpoint \d|Cannot |Invalid )/
            warn line
          end
        end
      end
    ensure
      disconnect
    end

    private

    def validate_capsule(mode, catalogs, rosters)
      gen1 = mode.wire_game_for(mode.handheld) == mode.handheld ? 0 : 1
      gen2 = 1 - gen1
      capsule = TimeCapsule.new(gen1: catalogs.fetch(gen1), gen2: catalogs.fetch(gen2))
      party = rosters.fetch(gen2)
      records = party.map { |member| [member.fetch(:record)].pack("H*") }
      issues = capsule.party_restrictions(records, roster: party.map { |member| member[:species] })
      return if issues.empty?

      slots = issues.map { |entry| "slot #{entry.fetch(:slot) + 1} (#{entry.fetch(:issues).join(', ')})" }
      raise ArgumentError, "Time Capsule restrictions in #{@games.fetch(gen2).capitalize}: #{slots.join(', ')}"
    end

    def publish_menu(parties, previous, decision)
      peer, local = parties
      if previous.nil?
        @store.attach_live_peer(@id, revision: @revision, token: @token, peer: peer)
        puts "Linked emulator ready in session #{@id}"
        return true
      end

      state = @store.session(@id)
      return false unless owned?(state)

      if decision.fetch(:phase) == "confirmed"
        @store.complete(@id, trade_number: decision.fetch(:trade_number) + 1,
                        live_report: { token: @token, party: local, peer: peer })
      else
        raise "Emulator party changed after cancellation" unless previous == parties

        @store.finish_live_cancellation(@id, revision: decision.fetch(:revision), token: @token)
      end
      true
    end

    def ask_for_move(endpoint, move, current, allowed)
      state = @store.session(@id)
      return "quit" unless owned?(state)

      @store.request_live_move(@id, revision: state.fetch(:revision), token: @token,
                               endpoint: endpoint, move: move, moves: current, allowed_slots: allowed)
      loop do
        state = @store.session(@id)
        return "quit" unless owned?(state)

        choice = state.fetch(:live_move)
        if choice.key?(:replacement)
          @store.finish_live_move(@id, revision: state.fetch(:revision), token: @token)
          slot = choice.fetch(:replacement)
          return slot ? "move #{slot}" : "skip"
        end
        sleep 0.1
      end
    end

    def read_saved_parties(snapshots)
      @games.each_with_index.map do |game, endpoint|
        player = endpoint + 1
        party = snapshots.fetch(["party", player])
        unless party == snapshots.fetch(["save", player])
          raise "Working party differs from the saved party on emulator #{player}"
        end

        decode_party([party].pack("H*"), game)
      end
    end

    def decode_party(bytes, game)
      record_size = RecordCodec.new(game: game, kind: :party).length
      slots = PartyPacket::SLOT_COUNT
      name_size = NameCodec::LENGTH
      records = slots + 2
      ots = records + slots * record_size
      nicknames = ots + slots * name_size
      count = bytes.getbyte(0)
      unless count.between?(1, slots) && bytes.getbyte(count + 1) == 255
        raise "Emulator reported an invalid party roster"
      end

      Array.new(count) do |slot|
        {
          species: bytes.getbyte(slot + 1),
          record: bytes.byteslice(records + slot * record_size, record_size).unpack1("H*"),
          ot: bytes.byteslice(ots + slot * name_size, name_size).unpack1("H*"),
          nickname: bytes.byteslice(nicknames + slot * name_size, name_size).unpack1("H*")
        }
      end
    end

    def wait_for_phase(*phases)
      loop do
        state = @store.session(@id)
        return unless owned?(state)
        return state if phases.include?(state.fetch(:phase))

        sleep 0.1
      end
    end

    def disconnect
      loop do
        state = @store.session(@id)
        return unless owned?(state)

        begin
          @store.disconnect(@id, revision: state.fetch(:revision))
          return
        rescue TradeStore::Conflict
          # A browser command changed the revision while the probe was shutting down.
        end
      end
    end

    def owned?(state)
      state[:live_token] == @token && %w[ready offered confirmed canceling].include?(state.fetch(:phase))
    end
  end
end
