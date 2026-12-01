require "test_helper"
require "bson"

class CutoverTest < ActiveSupport::TestCase
  setup do
    @start = Time.utc(2026, 11, 13, 3)
    @before, @fresh = Pathname(Dir.mktmpdir), Pathname(Dir.mktmpdir)
    @collin, @madeline, @ramen, @tofu = 4.times.map { BSON::ObjectId.new }
    digest = BCrypt::Password.create("old-password").to_s
    users = [ { _id: @collin, name: "Collin", email: "collin@example.com", password: digest }, { _id: @madeline, name: "Madeline", email: "madeline@example.com", password: digest } ]
    ramen = { _id: @ramen, user_id: @collin.to_s, recipe_name: "Ramen", created_at: @start - 2.months, instructions: "Boil.", image_url: "https://example.com/ramen.jpg", ingredients: [ { name: "Noodles" } ], view_count: 1 }
    tofu = { _id: @tofu, user_id: @madeline.to_s, recipe_name: "Tofu", created_at: @start - 1.month, instructions: "Fry.", ingredients: [ { name: "Tofu" } ] }

    # The dump Mise 2.0 was first loaded from
    dump(@before, "users", *users)
    dump(@before, "recipes", ramen, tofu)
    travel_to(@start) { MongoImport.new(@before, images: false).run }
    travel_to(@start) { attach_image(Recipe.find_by!(name: "Ramen")) }
    @since = @start + 30.minutes

    # Old Mise since then: Ramen only got views, Tofu was edited, Gnocchi and Bean Dip are new
    dump(@fresh, "users", *users)
    dump(@fresh, "recipes", ramen.merge(view_count: 9), tofu.merge(instructions: "Fry in old Mise."),
      { _id: BSON::ObjectId.new, created_at: @start + 1.day, user_id: @madeline.to_s, recipe_name: "Gnocchi", instructions: "Old Mise gnocchi.", ingredients: [] },
      { _id: BSON::ObjectId.new, created_at: @start + 1.day, user_id: @collin.to_s, recipe_name: "Bean Dip", ingredients: [] })

    # Mise 2.0 since then: Madeline edits Tofu, makes Gnocchi and plans it, fills her pantry, picks a theme and signs in
    travel_to(@start + 2.days) do
      @madeline_user = User.find_by!(email_address: "madeline@example.com")
      Recipe.find_by!(name: "Tofu").update!(instructions: "Fry in Mise 2.0.")
      gnocchi = @madeline_user.recipes.create!(name: "Gnocchi", instructions: "Mise 2.0 gnocchi.", ingredients_attributes: [ { name: "Potato", position: 0 } ])
      @madeline_user.planned_meals.create!(recipe: gnocchi, date: Date.new(2026, 12, 2))
      @madeline_user.pantry_items.create!(name: "Salt")
      @madeline_user.update!(dark_theme: "everforest", password: "new-password")
      @session = @madeline_user.sessions.create!
    end
  end

  teardown { [ @before, @fresh ].each { |dir| FileUtils.remove_entry(dir) } }

  test "everyone gets the fresh old Mise data, with what was made in Mise 2.0 put back on top" do
    photo = Recipe.find_by!(name: "Ramen").image.blob

    report = Cutover.new(@fresh, since: @since, before: @before, images: false).run

    assert Recipe.exists?(name: "Bean Dip"), "new in old Mise"
    assert_equal photo, Recipe.find_by!(name: "Ramen").image.blob, "photo reused, not downloaded again"
    assert_equal "Fry in Mise 2.0.", Recipe.find_by!(name: "Tofu").instructions
    assert_includes report.conflicts, "Tofu"
    assert_not_includes report.conflicts, "Ramen", "views are not edits"

    gnocchi = Recipe.where(name: "Gnocchi")
    assert_equal 1, gnocchi.count, "made in both apps: kept once"
    assert_equal "Mise 2.0 gnocchi.", gnocchi.first.instructions, "the newer one wins"
    assert_equal [ "Potato" ], gnocchi.first.ingredients.map(&:name)

    madeline = User.find_by!(email_address: "madeline@example.com")
    assert_equal [ gnocchi.first ], madeline.planned_meals.map(&:recipe)
    assert_equal [ "Salt" ], madeline.pantry_items.map(&:name)
    assert_equal "everforest", madeline.dark_theme
    assert madeline.authenticate("new-password"), "keeps the password she uses in Mise 2.0"
    assert_equal madeline, Session.find(@session.id).user, "stays signed in"
    assert User.find_by!(email_address: "collin@example.com").authenticate("old-password")
  end

  test "the report says what was kept" do
    text = Cutover.new(@fresh, since: @since, before: @before, images: false).run.to_s

    assert_match(/^  1 pantry items$/, text)
    assert_match(/^  1 edited recipes$/, text)
    assert_match(/Edited in both apps.*\n  Tofu/m, text)
  end

  private
    def dump(dir, collection, *documents)
      File.binwrite(dir.join("#{collection}.bson"), documents.map { |doc| doc.to_bson.to_s }.join)
    end
end
