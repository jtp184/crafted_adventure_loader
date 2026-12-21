require "fileutils"
require "open3"
require "tmpdir"

module CraftedAdventureLoader
  # Drives the stock trade menus with joypad input at named checkpoints.
  class EmulatorTrade
    STARTING_SPECIES = [[1, 4], [7, 25]].freeze
    TRADE_BUTTONS = [0x20, 0x10, 0x10].freeze
    PARTY_LENGTH = 2
    MENU_START = "LinkTradePartymonMenuLoop"
    GEN1_CONSOLE_OFFSET = 16
    GEN1_MENU_START = "TradeCenter_SelectMon.playerMonMenu_HandleInput"
    GEN1_OFFER_INPUTS = [
      ["TradeCenter_SelectMon.selectStatsMenuItem", 0x01],
      ["TradeCenter_SelectMon.selectTradeMenuItem", 0x10],
      ["TradeCenter_SelectMon.choseTrade", 0],
      ["WaitForTextScrollButtonPress", 0x10]
    ].freeze
    GEN2_OFFER_INPUTS = [
      ["LinkTrade_TradeStatsMenu.joy_loop", 0x01],
      ["LinkTrade_TradeStatsMenu.d_right", 0x10],
      ["LinkTrade_TradeStatsMenu.try_trade", 0],
      ["LinkTrade", 0]
    ].freeze
    WATCHES = %w[LinkTrade.canceled SaveAfterLinkTrade].freeze

    def initialize(probe, games, checkouts, reception: false, parties: nil, delay_frames: 0)
      @probe = File.expand_path(probe)
      @games = games.map(&:to_sym)
      @mode = LinkMode.new(handheld: @games.first, appliance: @games.last)
      @reception = reception
      @parties = parties
      @delay_frames = delay_frames

      @files = @games.zip(checkouts).map { |game, checkout| File.join(checkout, "poke#{game}") }
      @symbols = @files.map do |basename|
        File.readlines("#{basename}.sym").filter_map do |line|
          match = line.match(/^([\da-f]+):([\da-f]+) (\S+)$/i)
          [match[3], [match[1].to_i(16), match[2].to_i(16)]] if match
        end.to_h
      end
    end

    def verify
      Dir.mktmpdir("crafted-trade-menus") do |directory|
        arguments = @files.each_with_index.flat_map do |basename, endpoint|
          path = File.join(directory, "endpoint-#{endpoint}.txt")
          File.write(path, setup(endpoint) + "save_battery #{path}.sav\n")
          ["#{basename}.gbc", path]
        end
        trace, observations, status = Open3.capture3(@probe, *arguments)
        write_logs(trace, observations)
        raise "Trade did not finish. See #{@log_path}" unless status.success?

        @games.each_index do |endpoint|
          memory = verify_endpoint(observations, endpoint)
          verify_reopened_save(endpoint, "#{arguments[endpoint * 2 + 1]}.sav", memory)
        end
      end
      puts "#{@games.join(' / ')}: canceled once, traded twice, and reloaded both SRAM parties"
    end

    def control
      Dir.mktmpdir("crafted-live-menus") do |directory|
        arguments = @files.each_with_index.flat_map do |basename, endpoint|
          path = File.join(directory, "endpoint-#{endpoint}.txt")
          File.write(path, setup(endpoint))
          ["#{basename}.gbc", path]
        end
        Open3.popen2e(@probe, *arguments) do |commands, observations, child|
          commands.sync = true
          yield commands, observations
          commands.close
          raise "Stock menu probe exited with status #{child.value.exitstatus}" unless child.value.success?
        end
      end
    end

    private

    def write_logs(trace, observations)
      destination = File.expand_path(ENV.fetch("EMULATOR_MENU_OUTPUT", "../../local/emulator/menus"), __dir__)
      FileUtils.mkdir_p(destination)
      tag = @games.join("-")
      tag += "-reception" if @reception
      tag += "-delay-#{@delay_frames}" if @delay_frames.positive?
      prefix = File.join(destination, tag)
      File.write("#{prefix}.csv", trace)
      @log_path = "#{prefix}.log"
      File.write(@log_path, observations)
    end

    def verify_reopened_save(endpoint, battery, expected)
      symbols = @symbols.fetch(endpoint)
      boot = boot_script(endpoint)
      instructions = [
        "load_battery #{battery}", *boot,
        *call_routine(endpoint, "TryLoadSaveFile"),
        "dump %x %x" % [address(symbols, "wPartyCount"), memory_length(endpoint)]
      ]
      output, error, status = Open3.capture3(@probe, "#{@files.fetch(endpoint)}.gbc",
                                             stdin_data: instructions.join("\n") + "\n")
      raise "Could not reload side #{endpoint + 1}: #{error}" unless status.success?
      raise "Reloaded party differs for side #{endpoint + 1}" unless output.strip == expected.unpack1("H*")
    end

    def boot_script(endpoint)
      symbols = @symbols.fetch(endpoint)
      stack = gen2?(endpoint) ? "wStackTop" : "wStack"
      checkpoint = gen2?(endpoint) ? "IntroSequence" : "PlayIntro"
      # Complete GameInit's window setup before entering the Gen II link code.
      [
        "stack %x" % (address(symbols, stack) - 1),
        "poke ff40 e3", "af 11b0",
        "run 0 %x %x" % [address(symbols, "_Start"), address(symbols, checkpoint)]
      ]
    end

    def call_routine(endpoint, routine)
      symbols = @symbols.fetch(endpoint)
      bank, entry = symbols.fetch(routine)
      bank_register = gen2?(endpoint) ? "hROMBank" : "hLoadedROMBank"
      ["poke %x %x" % [address(symbols, bank_register), bank], "run %x %x c000" % [bank, entry]]
    end

    def setup(endpoint)
      return setup_gen1(endpoint) unless gen2?(endpoint)

      symbols = @symbols.fetch(endpoint)
      start = symbols.fetch(@mode.conversion? ? "Gen2ToGen1LinkComms" : "Gen2ToGen2LinkComms")
      clock = endpoint.zero? ? 2 : 1
      roster = roster_for(endpoint)
      trainer = names(endpoint)
      data = {
        "wLinkByteTimeout" => [0, 0x50],
        "wLinkMode" => [@mode.conversion? ? 1 : 2],
        "hROMBank" => [start.first],
        "hSerialConnectionStatus" => [clock],
        "hSerialSend" => [254],
        0xff01 => [254, clock == 1 ? 0x80 : 0x01],
        0xffff => [9],
        "wPlayerName" => trainer,
        "wPlayerID" => [0x12, 0x30 + endpoint],
        "wPartyCount" => [PARTY_LENGTH, *roster, 255],
        "wPartyMons" => roster.flat_map { |dex| record(endpoint, dex).bytes },
        "wPartyMonOTs" => trainer * PARTY_LENGTH,
        "wPartyMonNicknames" => roster.flat_map { |dex| nickname(dex) }
      }
      start = setup_reception(endpoint, start, data) if @reception
      stop = @mode.conversion? ? "Gen2ToGen1LinkComms" : MENU_START
      script(endpoint, start, stop, WATCHES, "sPokemonData", data) { |button| inputs_for(button) }
    end

    def live_party_data(endpoint)
      trainer, members = @parties.fetch(endpoint)
      {
        "wPlayerName" => trainer.fetch(:name).bytes,
        "wPlayerID" => [trainer.fetch(:trainer_id)].pack("n").bytes,
        "wPartyCount" => [members.size, *members.map { |member| member.fetch(:species) }, 255],
        "wPartyMons" => member_bytes(members, :record),
        (gen2?(endpoint) ? "wPartyMonOTs" : "wPartyMonOT") => member_bytes(members, :ot),
        (gen2?(endpoint) ? "wPartyMonNicknames" : "wPartyMonNicks") => member_bytes(members, :nickname)
      }
    end

    def member_bytes(members, key)
      [members.map { |member| member.fetch(key) }.join].pack("H*").bytes
    end

    def setup_reception(endpoint, start, data)
      symbols = @symbols.fetch(endpoint)
      work = address(symbols, "wLinkData")
      bank, console = start
      call = ->(symbol) { [0xcd, *[address(symbols, symbol)].pack("v").bytes] }
      # Stop on a false ROM script result so that a failure cannot enter the console.
      require_success = [0xfa, *[address(symbols, "wScriptVar")].pack("v").bytes, 0xb7, 0x20, 0x02, 0x18, 0xfe]
      request = @mode.conversion? ? "SetBitsForTimeCapsuleRequest" : "SetBitsForLinkTradeRequest"
      program = call.call(request)
      if endpoint == 1
        # Give the first endpoint a head start while this endpoint listens.
        program += [0x0e, 6, *call.call("DelayFrames")]
      end
      %w[WaitForLinkedFriend CheckLinkTimeout_Receptionist].each do |routine|
        program += call.call(routine) + require_success
      end
      if @mode.conversion?
        other_mode = [address(symbols, "wOtherPlayerLinkMode")].pack("v").bytes
        program += [0xfa, *other_mode, 0xb7, 0x28, 0x02, 0x18, 0xfe]
        program += call.call("EnterTimeCapsule")
      else
        program += call.call("CheckBothSelectedSameRoom") + require_success
      end
      program += [0xc3, *[console].pack("v").bytes]
      data.merge!(
        work => program, "wLinkMode" => [0],
        "hSerialConnectionStatus" => [255],
        0xff01 => [2, 0x80]
      )
      [bank, work]
    end

    def setup_gen1(endpoint)
      symbols = @symbols.fetch(endpoint)
      start = symbols.fetch("CableClub_DoBattleOrTrade")
      clock = endpoint.zero? ? 2 : 1
      roster = roster_for(endpoint)
      trainer = names(endpoint)
      data = {
        "wLinkState" => [2],
        "hLoadedROMBank" => [start.first],
        "hSerialConnectionStatus" => [clock],
        "hSerialSendData" => [254],
        0xff01 => [254, clock == 1 ? 0x80 : 0x01],
        0xffff => [13],
        "wPlayerName" => trainer,
        "wPlayerID" => [0x12, 0x30 + endpoint],
        "wPartyCount" => [PARTY_LENGTH, *roster, 255],
        "wPartyMons" => roster.flat_map { |species| record(endpoint, species).bytes },
        "wPartyMonOT" => trainer * PARTY_LENGTH,
        "wPartyMonNicks" => roster.flat_map { |species| nickname(species) }
      }
      start = setup_gen1_reception(endpoint, start, data) if @reception
      stop = @mode.conversion? ? "CableClub_DoBattleOrTradeAgain" : GEN1_MENU_START
      script(endpoint, start, stop,
             watches_for(endpoint), "sPartyData", data) { |button| gen1_inputs(button) }
    end

    def setup_gen1_reception(endpoint, start, data)
      symbols = @symbols.fetch(endpoint)
      work = address(symbols, "wSerialRandomNumberListBlock")
      bank, console = start
      call = ->(symbol) { [0xcd, *[address(symbols, symbol)].pack("v").bytes] }
      program = call.call("Serial_TryEstablishingExternallyClockedConnection")
      if endpoint == 1
        program += [0x0e, 6, *call.call("DelayFrames")]
      end
      program += call.call("CableClubNPC.receivedPokedex")
      program += [0x18, 0xfe]
      state = [address(symbols, "wLinkState")].pack("v").bytes
      link_action = [address(symbols, "wSerialExchangeNybbleSendData")].pack("v").bytes
      enter_console = [
        0xaf, 0xea, *link_action, 0x3e, 2, 0xea, *state,
        0x0e, 80, *call.call("DelayFrames"), 0xc3, *[console].pack("v").bytes
      ]
      if program.length > GEN1_CONSOLE_OFFSET ||
         work + GEN1_CONSOLE_OFFSET + enter_console.length > address(symbols, "wPartyCount")
        raise "Reception trampoline exceeds the Gen I serial buffer"
      end
      data.merge!(
        work => program, (work + GEN1_CONSOLE_OFFSET) => enter_console, "wLinkState" => [0],
        "hSerialConnectionStatus" => [255],
        0xff01 => [2, 0x80]
      )
      [bank, work]
    end

    def script(endpoint, start, menu, checkpoints, save, data)
      symbols = @symbols.fetch(endpoint)
      data.merge!(live_party_data(endpoint)) if @parties
      pokes = data.flat_map do |symbol, bytes|
        location = symbol.is_a?(Integer) ? symbol : address(symbols, symbol)
        bytes.map.with_index { |byte, index| "poke %x %x" % [location + index, byte] }
      end
      inputs = if @parties
                 live_inputs(endpoint, symbols)
               else
                 TRADE_BUTTONS.each_with_index.flat_map do |confirmation, attempt|
                   sequence = yield(confirmation)
                   if endpoint == 1 && attempt.zero? && @delay_frames.positive?
                     sequence[0] = [*sequence.first, @delay_frames]
                   end
                   key_instructions(symbols, sequence)
                 end
               end
      if @reception && !gen2?(endpoint)
        # The room selection has been exchanged. Start at the console after the synthetic map transition.
        reception_keys = [
          "key %x %x 10" % symbols.fetch("CableClubNPC.establishedConnection"),
          "jump %x %x %x" % [*symbols.fetch("LinkMenu.updateCursorPosition"),
                             address(symbols, "wSerialRandomNumberListBlock") + GEN1_CONSOLE_OFFSET]
        ]
        inputs = [*reception_keys, "repeat #{reception_keys.size}", *inputs]
      end
      watches = checkpoints.map { |symbol| "watch %x %x" % symbols.fetch(symbol) }
      output = [
        "result %x %x" % [address(symbols, "wPartyCount"), memory_length(endpoint)],
        "battery %x %x %x" % [*symbols.fetch(save), memory_length(endpoint)],
        "link %x %x %x" % [*start, address(symbols, menu)]
      ]
      save_routine = gen2?(endpoint) ? "_SaveGameData" : "SaveGameData"
      bank_register = gen2?(endpoint) ? "hROMBank" : "hLoadedROMBank"
      [*boot_script(endpoint), *pokes, *call_routine(endpoint, save_routine),
       "poke %x %x" % [address(symbols, bank_register), start.first], *inputs, *watches, *output].join("\n") + "\n"
    end

    def key_instructions(symbols, inputs)
      inputs.map { |symbol, mask, delay| "key %x %x %x %d" % [*symbols.fetch(symbol), mask, delay || 0] }
    end

    def live_inputs(endpoint, symbols)
      if gen2?(endpoint)
        cursor, base, menu, inputs, confirm = ["wMenuCursorY", 1, MENU_START, GEN2_OFFER_INPUTS, "ScrollingMenuJoypad"]
        exit_menu, exit_stop = %w[LinkTradeOTPartymonMenuCheckCancel.loop1 ExitLinkCommunications]
        forget, move, hm_table = %w[ForgetMove wPutativeTMHMMove IsHMMove.HMMoves]
      else
        cursor, base, menu, inputs, confirm = ["wCurrentMenuItem", 0, GEN1_MENU_START, GEN1_OFFER_INPUTS, "DisplayTwoOptionMenu"]
        exit_menu, exit_stop = %w[TradeCenter_SelectMon.cancelMenuItem_Loop ReturnToCableClubRoom]
        forget, move, hm_table = %w[TryingToLearn wMoveNum HMMoves]
      end
      [
        "cursor %x %d" % [address(symbols, cursor), base],
        "choose %x %x" % symbols.fetch(menu),
        *key_instructions(symbols, inputs),
        "confirm %x %x" % symbols.fetch(confirm),
        "leave %x %x %x" % [*symbols.fetch(exit_menu), address(symbols, exit_stop)],
        "move %x %x %x %x" % [*symbols.fetch(forget), address(symbols, move), address(symbols, hm_table)]
      ]
    end

    def inputs_for(confirmation)
      [
        [MENU_START, 0x10],
        *GEN2_OFFER_INPUTS,
        ["ScrollingMenuJoypad", confirmation],
        [confirmation == 0x20 ? "LinkTrade.canceled" : "LinkTrade.try_trade", 0]
      ]
    end

    def gen1_inputs(confirmation)
      inputs = [
        [GEN1_MENU_START, 0x10],
        *GEN1_OFFER_INPUTS,
        ["DisplayTwoOptionMenu", confirmation]
      ]
      if confirmation == 0x20
        inputs << ["TradeCenter_Trade.tradeCancelled", 0]
      else
        inputs.push(["TradeCenter_Trade.doTrade", 0x10], ["SavePartyAndDexData", 0])
      end
      inputs
    end

    def gen2?(endpoint) = GAMES.fetch(@games.fetch(endpoint)) != GAMES.fetch(:red)
    def watches_for(endpoint) = gen2?(endpoint) ? WATCHES : %w[TradeCenter_Trade.tradeCancelled SavePartyAndDexData]

    GEN1_INDEX = { 1 => 153, 4 => 176, 7 => 177, 25 => 84 }.freeze
    GEN1_TYPES = { 1 => [22, 3], 4 => [20, 20], 7 => [21, 21], 25 => [23, 23] }.freeze
    def roster_for(endpoint, source = endpoint)
      dex_numbers = STARTING_SPECIES.fetch(source)
      gen2?(endpoint) ? dex_numbers : dex_numbers.map { |dex| GEN1_INDEX.fetch(dex) }
    end

    def codec(endpoint) = RecordCodec.new(game: @games.fetch(endpoint), kind: :party)
    def memory_length(endpoint)
      nickname_count = @parties ? PartyPacket::SLOT_COUNT : PARTY_LENGTH
      8 + PartyPacket::SLOT_COUNT * (codec(endpoint).length + 11) + nickname_count * 11
    end

    def record(endpoint, species)
      record_codec = codec(endpoint)
      decoded = record_codec.decode("\0" * record_codec.length).merge(
        species: species, moves: [33, 0, 0, 0], ot_id: ot_id(endpoint, species),
        level: 12, hp: 33, max_hp: 33
      )
      unless gen2?(endpoint)
        decoded[:type1], decoded[:type2] = GEN1_TYPES.fetch(dex_number(species))
        decoded[:box_level] = decoded.fetch(:level)
      end
      decoded[:pp][0] = { remaining: 35, ups: 0 }
      record_codec.encode(decoded)
    end

    def names(endpoint) = [0x80 + endpoint, *[0x50] * 10]
    def dex_number(species) = GEN1_INDEX.key(species) || species
    def nickname(species) = [0x80 + dex_number(species), *[0x50] * 10]
    def ot_id(endpoint, species) = ((endpoint + 1) << 8) | dex_number(species)

    def address(symbols, symbol) = symbols.fetch(symbol).last

    def verify_endpoint(output, endpoint)
      player = endpoint + 1
      lines = output.lines.map(&:strip)
      symbols = @symbols.fetch(endpoint)
      canceled, saved = watches_for(endpoint).map { |symbol| "watch %d,%04x" % [player, address(symbols, symbol)] }
      saves = @reception && !gen2?(endpoint) ? 3 : 2
      raise "Wrong cancel/save counts for side #{player}" unless lines.count(canceled) == 1 && lines.count(saved) == saves

      memory = extract(lines, "party #{player},")
      battery = extract(lines, "save #{player},")
      raise "SRAM differs from WRAM for side #{player}" unless memory == battery && memory.bytesize == memory_length(endpoint)

      source = 1 - endpoint
      roster = roster_for(endpoint, source)
      raise "Wrong final roster on side #{player}" unless memory.byteslice(0, 4).bytes == [2, *roster, 255]

      record_codec = codec(endpoint)
      roster.each_with_index do |dex, slot|
        mon = record_codec.decode(memory.byteslice(8 + slot * record_codec.length, record_codec.length))
        raise "Wrong final species or OT ID on side #{player}" unless
          mon.values_at(:species, :ot_id) == [dex, ot_id(source, dex)]

        ot = memory.byteslice(8 + 6 * record_codec.length + slot * 11, 11).bytes
        nick = memory.byteslice(8 + 6 * (record_codec.length + 11) + slot * 11, 11).bytes
        raise "Wrong final OT or nickname on side #{player}" unless ot == names(source) && nick == nickname(dex)
      end
      memory
    end

    def extract(lines, prefix)
      hex = lines.find { |line| line.start_with?(prefix) }&.delete_prefix(prefix)
      raise "Missing #{prefix.chomp(',')} verification bytes" unless hex&.match?(/\A[0-9a-f]+\z/)

      [hex].pack("H*")
    end
  end
end
