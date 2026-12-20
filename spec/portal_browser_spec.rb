require_relative "support/browser"

RSpec.describe "Trading portal", type: :feature, browser: true do
  include BrowserSupport
  include Capybara::DSL
  include Capybara::RSpecMatchers

  before do
    setup_portal
    Capybara.current_driver = :crafted_chromium
  end

  after do
    page.driver.quit
    FileUtils.remove_entry(@workspace)
  end

  it "builds a team, cancels an offer, trades twice and saves the final party" do
    visit "/"
    expect(page).to have_text("Create a trainer and a team")
    fill_in "Name", with: "RED", exact: true
    fill_in "Trainer ID", with: "101"
    select "Classic", from: "Portal sprite"
    click_button "Save trainer"

    click_link "Silver", exact: true
    select "Charmander", from: "Species"
    fill_in "Level", with: "12", exact: true
    fill_in "Original trainer ID", with: "101"
    select "On", from: "Shiny DV preset"
    click_button "Fill defaults"
    expect(page).to have_field("Fields JSON", with: /"dvs":\s*\[\s*10,\s*10,\s*10,\s*10/m)
    fill_in "Original trainer name", with: "RED"
    fill_in "Nickname", with: "EMBER"
    click_button "Encode Pokémon"
    expect(page).to have_button("Add to team draft", disabled: false)
    capture("01-pokemon-builder")
    click_button "Add to team draft"
    expect(page).to have_text("1 of 6 slots used")
    click_link "Return to teams"

    draft = JSON.parse(find_field("Party JSON").value)
    draft += [member(7, "SHELL", ot: "RED"), member(1, "FERN", ot: "RED")]
    fill_in "Party JSON", with: JSON.generate(draft)
    fill_in "Team name", with: "Route One"
    click_button "Save team"
    expect(page).to have_select("Team", with_options: ["Route One · Silver"])
    select "crystal", from: "Handheld game"
    click_button "Open session"

    stage("SPARK", 25, slot: 2)
    capture("02-trade-offer")
    click_button "Cancel offer"
    expect(page).to have_text("No completed trades.")
    expect(page).to have_text("SHELL")

    stage("SPARK", 25, slot: 2)
    click_button "Confirm offer"
    click_button "Simulate completion"
    expect(page).to have_no_text("SHELL")
    within("section", text: "Your party") { expect(page.all("li").last).to have_text("SPARK") }

    stage("PUFF", 39, slot: 3)
    click_button "Confirm offer"
    click_button "Simulate completion"
    click_button "End session"
    within("section", text: "Your party") do
      expect(page).to have_text("PUFF")
      expect(page).to have_no_text("SPARK")
    end
    within("section", text: "Trade history") do
      expect(page.all("li").map(&:text)).to match([/SPARK.*BLUE/, /PUFF.*BLUE/])
    end
    capture("03-completed-trades")
    fill_in "Final team name", with: "After Cable Club"
    click_button "Save as team"
    expect(page).to have_select("Team", with_options: ["Route One · Silver", "After Cable Club · Silver"])

    within("form[action='/teams/from-collection']") do
      check("PUFF", match: :prefer_exact)
      fill_in "Team name", with: "Collection Pick"
      click_button "Save selected Pokémon as team"
    end
    expect(page).to have_select("Team", with_options: ["Collection Pick · Silver"])
    capture("04-collection")
  end

  it "reconciles a disconnected confirmation after reopening the persistent session" do
    store = CraftedAdventureLoader::TradeStore.new(@database_path)
    trainer = store.save_trainer(name: "RED", trainer_id: 101, sprite: "classic")
    team = store.save_team(name: "Route One", game: "silver", party: [member(4, "EMBER", ot: "RED")])
    id = store.start_session(trainer_id: trainer, team_id: team, remote_game: "crystal")
    store.close

    visit "/sessions/#{id}"
    stage("SPARK", 25, slot: 1)
    click_button "Confirm offer"
    click_button "End session"
    expect(page).to have_button("Trade completed")
    page.driver.browser.manage.window.resize_to(430, 950)
    capture("05-mobile-reconciliation")
    click_button "Trade completed"
    expect(page).to have_text("Closed")
    within("section", text: "Your party") { expect(page).to have_text("SPARK") }
    within("section", text: "Trade history") { expect(page.all("li").size).to eq(1) }
  end
end
