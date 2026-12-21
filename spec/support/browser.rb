require "capybara"
require "capybara/dsl"
require "capybara/rspec/matchers"
require "selenium-webdriver"
require "tmpdir"
require "fileutils"
require "json"
require_relative "../../lib/crafted_adventure_loader"

module BrowserSupport
  ROOT = File.expand_path("../..", __dir__)
  SCREENSHOTS = File.expand_path(ENV.fetch("SCREENSHOT_DIR", "local/screenshots"), ROOT)
  Loader = CraftedAdventureLoader

  def setup_portal
    @workspace = Dir.mktmpdir("crafted-adventure-browser")
    @database_path = File.join(@workspace, "portal.sqlite3")
    @catalog_dir = File.join(@workspace, "catalogs")
    FileUtils.mkdir_p(@catalog_dir)
    %w[crystal silver].each { |game| write_catalog(game) }
    ENV["CRAFTED_ADVENTURE_DB"] = @database_path
    ENV["CRAFTED_ADVENTURE_CATALOGS"] = @catalog_dir
    ENV["CRAFTED_ADVENTURE_SIMULATION"] = "1"
    require_relative "../../app"
    app = Loader::Portal
    app.set :database_path, @database_path
    app.set :catalog_path, @catalog_dir
    app.set :simulation, true
    store = Loader::TradeStore.new(@database_path)
    store.close
    Capybara.app = app
  end

  def write_catalog(game)
    species = { 1 => "BULBASAUR", 4 => "CHARMANDER", 7 => "SQUIRTLE", 25 => "PIKACHU", 39 => "JIGGLYPUFF",
                64 => "KADABRA", 65 => "ALAKAZAM" }
    @charmap = ("A".."Z").map.with_index { |token, index| { token: token, byte: 0x80 + index } }
    pokemon = species.map do |id, name|
      { id: id, symbol: name, evolution_table: "NoEvolution",
        front_sprite_path: "gfx/pokemon/#{name.downcase}/front.png",
        base_stats: { hp: 45, attack: 49, defense: 49, speed: 45, special_attack: 65, special_defense: 65 } }
    end
    catalog = {
      game: game, charmap: @charmap, pokemon: pokemon, item_ids: {},
      species: species.map { |id, name| { id: id, name: name } },
      moves: [{ id: 60, symbol: "PSYBEAM", name: "PSYBEAM", pp: 20 }],
      evolutions_and_moves: { NoEvolution: { evolutions: [] } }
    }
    File.write(File.join(@catalog_dir, "#{game}.json"), JSON.generate(catalog))
  end

  def member(species, nickname, ot: "BLUE")
    codec = Loader::RecordCodec.new(game: :silver, kind: :party)
    fields = codec.decode("\0" * codec.length).merge(species: species, level: 12, ot_id: 202)
    names = Loader::NameCodec.new(@charmap)
    {
      record: codec.encode(fields).unpack1("H*"),
      nickname: names.encode(nickname).unpack1("H*"),
      ot: names.encode(ot).unpack1("H*")
    }
  end

  def capture(name, size: nil)
    FileUtils.mkdir_p(SCREENSHOTS)
    window = page.current_window
    original_size = window.size if size
    window.resize_to(*size) if size
    page.save_screenshot(File.join(SCREENSHOTS, "#{name}.png"))
  ensure
    window.resize_to(*original_size) if original_size
  end

  def stage(nickname, species, slot:)
    find_field("Your slot").find("option[value='#{slot - 1}']").select_option
    fill_in "Peer party JSON", with: JSON.generate([member(species, nickname)])
    click_button "Stage offer"
    expect(page).to have_button("Confirm offer")
  end
end

Capybara.register_driver :crafted_chromium do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.binary = ENV.fetch("CHROMIUM_BINARY", "/usr/bin/chromium")
  options.add_argument("--headless=new")
  options.add_argument("--window-size=1440,1240")
  options.add_argument("--no-sandbox") if Process.uid.zero?
  service = Selenium::WebDriver::Chrome::Service.new(path: ENV.fetch("CHROMEDRIVER", "/usr/bin/chromedriver"))
  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options, service: service)
end

RSpec.configure do |config|
  config.filter_run_excluding browser: true unless ENV["BROWSER_SPECS"] == "1"
end
