require "digest/sha1"

require "open3"

module CraftedAdventureLoader
  module Catalog
    DEFAULT_PRET_ROOT = File.expand_path("../../../../pret", __dir__)

    def self.import(game, pret_root: ENV.fetch("PRET_ROOT", DEFAULT_PRET_ROOT))
      game = game.to_sym
      checkout = GAMES.fetch(game)
      source = File.join(pret_root, checkout)
      revision, error, status = Open3.capture3("git", "-C", source, "rev-parse", "HEAD")
      raise ArgumentError, error.strip unless status.success?

      names = File.readlines(File.join(source, "data/pokemon/names.asm"), encoding: "UTF-8")
      species = names.filter_map do |line|
        next unless line.match?(/^\s*dname\b/)

        line.match(/^\s*dname\s+"([^"]+)"\s*(?:;.*)?$/)&.[](1) ||
          raise(ArgumentError, "Unsupported species entry: #{line.strip}")
      end
      expected_count = checkout == "pokered" ? 190 : 256
      raise ArgumentError, "Expected #{expected_count} species rows" unless species.size == expected_count

      charmap = File.readlines(File.join(source, "constants/charmap.asm"), encoding: "UTF-8")
      # Alternate font maps in Crystal are scoped with PUSHC/POPC.
      depth = 0
      entries = charmap.filter_map do |line|
        depth += 1 if line.match?(/^\s*pushc\b/i)
        depth -= 1 if line.match?(/^\s*popc\b/i)
        next unless depth.zero? && line.match?(/^\s*charmap\b/i)

        match = line.match(/^\s*charmap\s+"([^"]+)",\s*\$([\da-f]{2})\b/i)
        raise ArgumentError, "Unsupported character mapping: #{line.strip}" unless match

        { token: match[1], byte: match[2].to_i(16) }
      end

      {
        game: game, language: "en", checkout: checkout, revision: revision.strip,
        rom_sha1: rom_sha1(source, game),
        species: species.map.with_index(1) do |name, index|
          { table_index: index, id: index & 0xff, name: name }
        end,
        charmap: entries, **GameData.new(source, gen1: checkout == "pokered").import
      }
    end
    def self.rom_sha1(source, game)
      path = File.join(source, "poke#{game}.gbc")
      Digest::SHA1.file(path).hexdigest if File.file?(path)
    end
    private_class_method :rom_sha1
  end
end
