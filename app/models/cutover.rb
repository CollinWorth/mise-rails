# The one-time move of everyone from old Mise to Mise 2.0.
#
# Mise 2.0 was loaded from an April dump of old Mise, and since then some people used both apps.
# The cutover reloads everything from a fresh dump of old Mise, then puts back what people made or
# changed in Mise 2.0 after the first load (`since`):
#
# - recipes made in Mise 2.0, and recipes edited there (when old Mise changed the same recipe too, Mise 2.0 wins
#   and the recipe is listed as a conflict)
# - planned meals, grocery items, ratings, comments, likes and follows made in Mise 2.0
# - things only Mise 2.0 has: pantry, collections, the cooking log, settings, Siri shortcut keys and sign-ins
#   (so nobody is signed out), and the password of anyone who has signed in to Mise 2.0
#
# `before` is the dump Mise 2.0 was first loaded from; it tells which recipes old Mise changed since.
# It all runs in one transaction. Run it with `bin/rails cutover:run`.
class Cutover
  RECIPE_FIELDS = %w[name instructions prep_time cook_time servings cuisine category tags public modified source_url].freeze
  NOT_EDITS = %w[view_count like_count].freeze
  USER_SETTINGS = %w[appearance light_theme dark_theme time_zone shortcut_token_digest whats_new_seen_id].freeze

  Report = Data.define(:import, :kept, :conflicts) do
    def to_s
      lines = [ import.to_s, "", "Kept from Mise 2.0:" ] + kept.map { |what, count| "  #{count} #{what}" }
      lines += [ "", "Edited in both apps (Mise 2.0 version kept):" ] + conflicts.map { |name| "  #{name}" } if conflicts.any?
      lines.join("\n")
    end
  end

  def initialize(dir, since:, before:, uploads: nil, images: true)
    @dir = Pathname(dir)
    @since = since
    @before = Pathname(before)
    @uploads = uploads
    @images = images
    @kept = Hash.new(0)
    @conflicts = []
  end

  def run
    snapshot = take_snapshot
    @earlier = MongoImport.read(@before.join("recipes.bson")).index_by { |doc| doc["_id"].to_s }
    keep = snapshot[:recipes].filter_map { |recipe| recipe[:image] } + snapshot[:photos].values
    import = nil
    ActiveRecord::Base.transaction do
      import = MongoImport.new(@dir, uploads: @uploads, images: @images && method(:new_photo?), keep_images: keep)
      result = import.run(purge: false)
      restore(snapshot, import)
      reuse_photos(snapshot[:photos])
      @report = Report.new(import: result, kept: @kept, conflicts: @conflicts)
    end
    unused = keep - ActiveStorage::Attachment.where(blob_id: keep).pluck(:blob_id) # photos of recipes gone or re-photographed in old Mise
    purge(import.dropped_images + unused)
    @report
  end

  # Everything that must survive, as plain data keyed by things that outlive the reload
  # (email addresses, and a recipe's owner + created_at, which the import copies from old Mise).
  def take_snapshot
    recipe_keys = recipe_keys_by_id
    {
      photos: ActiveStorage::Attachment.where(record_type: "Recipe", name: "image").pluck(:record_id, :blob_id).to_h { |id, blob_id| [ recipe_keys[id], blob_id ] },
      users: User.includes(:sessions).map { |user| user_snapshot(user) },
      recipes: Recipe.includes(:user, :ingredients, :image_attachment).where("recipes.created_at > :since OR recipes.updated_at > :since", since: @since).map { |recipe| recipe_snapshot(recipe, recipe_keys) },
      planned_meals: PlannedMeal.includes(:user).where("created_at > ?", @since).map { |meal| meal.attributes.slice("date", "multiplier", "title").merge(user: meal.user.email_address, recipe: recipe_keys[meal.recipe_id]) },
      grocery_items: GroceryItem.includes(:sources, grocery_list: :user).where("created_at > ?", @since).map do |item|
        item.attributes.slice("name", "quantity", "unit", "category", "checked").merge(user: item.grocery_list.user.email_address,
          sources: item.sources.map { |source| source.attributes.slice("recipe_name", "planned_on", "quantity", "unit").merge(recipe: recipe_keys[source.recipe_id]) })
      end,
      pantry_items: PantryItem.includes(:user).map { |item| item.attributes.slice("name", "normalized_name", "created_at").merge(user: item.user.email_address) },
      collections: Collection.includes(:user, :collection_recipes).map do |collection|
        collection.attributes.slice("name", "description", "public", "created_at").merge(user: collection.user.email_address, recipes: collection.collection_recipes.map { |link| recipe_keys[link.recipe_id] })
      end,
      cookings: Cooking.includes(:user).map { |cooking| cooking.attributes.slice("recipe_name", "cooked_on", "created_at").merge(user: cooking.user.email_address, recipe: recipe_keys[cooking.recipe_id]) },
      ratings: Rating.includes(:user).where("created_at > ? OR updated_at > ?", @since, @since).map { |rating| rating.attributes.slice("value", "created_at").merge(user: rating.user.email_address, recipe: recipe_keys[rating.recipe_id]) },
      comments: Comment.includes(:user).where("created_at > ?", @since).map { |comment| comment.attributes.slice("body", "created_at").merge(user: comment.user.email_address, recipe: recipe_keys[comment.recipe_id]) },
      likes: Like.includes(:user).map { |like| { user: like.user.email_address, recipe: recipe_keys[like.recipe_id], created_at: like.created_at } },
      follows: Follow.includes(:follower, :followed).where("created_at > ?", @since).map { |follow| { follower: follow.follower.email_address, followed: follow.followed.email_address } }
    }
  end

  private
    def user_snapshot(user)
      used_mise2 = user.created_at > @since || user.sessions.any? { |session| session.created_at > @since }
      user.attributes.slice("name", "email_address", "password_digest", "created_at", *USER_SETTINGS).merge(
        used_mise2:, sessions: user.sessions.map { |session| session.attributes.slice("id", "ip_address", "user_agent", "created_at", "updated_at") })
    end

    def recipe_snapshot(recipe, recipe_keys)
      recipe.attributes.slice(*RECIPE_FIELDS, "created_at", "updated_at").transform_keys(&:to_sym).merge(
        key: recipe_keys[recipe.id], new: recipe.created_at > @since, original: recipe_keys[recipe.original_id], image: recipe.image_attachment&.blob_id,
        ingredients: recipe.ingredients.map { |ingredient| ingredient.attributes.slice("name", "quantity", "unit", "section", "position") })
    end

    # A recipe is found again by its owner and created_at (the import copies both from old Mise).
    # Seeded recipes can share a created_at; only then is the name added to tell them apart.
    def recipe_keys_by_id
      recipes = Recipe.includes(:user).to_a
      shared = recipes.group_by { |recipe| [ recipe.user.email_address, recipe.created_at.to_i ] }.select { |_, group| group.size > 1 }.keys.to_set
      recipes.to_h do |recipe|
        key = [ recipe.user.email_address, recipe.created_at.to_i ]
        [ recipe.id, shared.include?(key) ? key + [ recipe.name ] : key ]
      end
    end

    def restore(snapshot, import)
      @users = User.all.index_by(&:email_address)
      snapshot[:users].each { |user| restore_user(user) }
      @recipes = recipe_keys_by_id.to_h { |id, key| [ key, Recipe.find(id) ] }
      @changed_in_old, @new_in_old = changed_in_old_mise(import)
      snapshot[:recipes].each { |recipe| restore_recipe(recipe) }
      snapshot[:recipes].each { |recipe| link_original(recipe) }
      restore_rows(snapshot)
    end

    def restore_user(data)
      user = @users[data["email_address"]]
      if user.nil?
        return unless data[:used_mise2] # someone old Mise deleted, who never came to Mise 2.0

        user = User.create!(data.slice("name", "email_address", "password_digest", "created_at"))
        @users[user.email_address] = user
        @kept["new accounts"] += 1
      end
      user.update_columns(data.slice(*USER_SETTINGS).merge(data[:used_mise2] ? data.slice("password_digest") : {}))
      data[:sessions].each { |session| Session.insert(session.merge("user_id" => user.id)) }
      @kept["sign-ins"] += data[:sessions].size
      reset_ids(Session) if data[:sessions].any?
    end

    def restore_recipe(data)
      owner = @users[data[:key].first] or return
      if data[:new]
        # Made in both apps (same owner and name): the newer one wins.
        recipe = owner.recipes.find { |twin| @new_in_old.include?(twin.id) && twin.name.casecmp?(data[:name]) }
        if recipe && recipe.created_at > data[:updated_at]
          @recipes[data[:key]] = recipe
          return @kept["recipes made in both apps (old Mise version newer, kept)"] += 1
        end
      else
        recipe = @recipes[data[:key]]
        @conflicts << data[:name] if recipe && @changed_in_old.include?(recipe.id)
      end
      recipe ||= owner.recipes.build
      recipe.assign_attributes(data.slice(*RECIPE_FIELDS.map(&:to_sym), :created_at))
      recipe.ingredients = data[:ingredients].map { |row| Ingredient.new(row) }
      recipe.save!(validate: false)
      if data[:image]
        ActiveStorage::Attachment.where(record: recipe, name: "image").delete_all
        ActiveStorage::Attachment.insert({ record_type: "Recipe", record_id: recipe.id, name: "image", blob_id: data[:image], created_at: Time.current })
      end
      @recipes[data[:key]] = recipe
      @kept[data[:new] ? "new recipes" : "edited recipes"] += 1
    end

    def link_original(data)
      recipe, original = @recipes[data[:key]], @recipes[data[:original]]
      recipe.update_columns(original_id: original.id) if recipe && original
    end

    def restore_rows(snapshot)
      snapshot[:planned_meals].each do |row|
        user, recipe = @users[row[:user]], @recipes[row[:recipe]]
        next unless user && (recipe || row["title"].present?)
        next if user.planned_meals.exists?(date: row["date"], recipe_id: recipe&.id, title: row["title"])

        count("planned meals") { user.planned_meals.create!(row.slice("date", "multiplier", "title").merge(recipe:)) }
      end

      snapshot[:grocery_items].each do |row|
        user = @users[row[:user]] or next
        list = user.grocery_list || user.create_grocery_list!
        next if list.items.where("LOWER(name) = ?", row["name"].downcase).exists?

        count("grocery items") do
          item = list.items.create!(row.slice("name", "quantity", "unit", "category", "checked"))
          row[:sources].each { |source| item.sources.create!(source.slice("recipe_name", "planned_on", "quantity", "unit").merge(recipe: @recipes[source[:recipe]])) }
        end
      end

      snapshot[:pantry_items].each do |row|
        user = @users[row[:user]] or next
        count("pantry items") { user.pantry_items.create!(row.slice("name", "normalized_name", "created_at")) } unless user.pantry_items.exists?(normalized_name: row["normalized_name"])
      end

      snapshot[:collections].each do |row|
        user = @users[row[:user]] or next
        count("collections") do
          collection = user.collections.create!(row.slice("name", "description", "public", "created_at"))
          row[:recipes].filter_map { |key| @recipes[key] }.uniq.each { |recipe| collection.collection_recipes.create!(recipe:) }
        end
      end

      snapshot[:cookings].each do |row|
        user = @users[row[:user]] or next
        count("cookings") { user.cookings.create!(row.slice("recipe_name", "cooked_on", "created_at").merge(recipe: @recipes[row[:recipe]])) }
      end

      snapshot[:ratings].each do |row|
        user, recipe = @users[row[:user]], @recipes[row[:recipe]]
        next unless user && recipe

        count("ratings") { Rating.find_or_initialize_by(user:, recipe:).update!(row.slice("value", "created_at")) }
      end

      snapshot[:comments].each do |row|
        user, recipe = @users[row[:user]], @recipes[row[:recipe]]
        count("comments") { Comment.create!(user:, recipe:, body: row["body"], created_at: row["created_at"]) } if user && recipe
      end

      snapshot[:likes].each do |row|
        user, recipe = @users[row[:user]], @recipes[row[:recipe]]
        count("likes") { Like.create!(user:, recipe:, created_at: row[:created_at]) } if user && recipe && !Like.exists?(user:, recipe:)
      end

      snapshot[:follows].each do |row|
        follower, followed = @users[row[:follower]], @users[row[:followed]]
        count("follows") { Follow.create!(follower:, followed:) } if follower && followed && !Follow.exists?(follower:, followed:)
      end
    end

    def count(what)
      yield
      @kept[what] += 1
    end

    # Ids of freshly loaded recipes that old Mise changed, and that it made, after the dump Mise 2.0 started from.
    # Views and likes are counted on the recipe itself in old Mise; they are not edits.
    def changed_in_old_mise(import)
      earlier = @earlier
      changed, made = Set.new, Set.new
      MongoImport.read(@dir.join("recipes.bson")).each do |doc|
        recipe = import.recipes[doc["_id"].to_s] or next
        previous = earlier[doc["_id"].to_s]
        if previous.nil? then made << recipe.id
        elsif previous.to_h.except(*NOT_EDITS) != doc.to_h.except(*NOT_EDITS) then changed << recipe.id
        end
      end
      [ changed, made ]
    end

    # Photos already in Mise 2.0 are reused; only recipes that are new in old Mise, or got a different photo there, are downloaded.
    def new_photo?(doc)
      previous = @earlier[doc["_id"].to_s]
      previous.nil? || previous["image_url"] != doc["image_url"]
    end

    def reuse_photos(photos)
      attached = ActiveStorage::Attachment.where(record_type: "Recipe", name: "image").pluck(:record_id).to_set
      @recipes.each do |key, recipe|
        blob_id = photos[key]
        next if blob_id.nil? || attached.include?(recipe.id)

        ActiveStorage::Attachment.insert({ record_type: "Recipe", record_id: recipe.id, name: "image", blob_id:, created_at: Time.current })
        attached << recipe.id
        @kept["photos reused"] += 1
      end
    end

    # Old photo files go once the new data is safely in. A failure here only leaves unused files behind.
    def purge(blob_ids)
      ActiveStorage::Blob.where(id: blob_ids).find_each(&:purge)
    rescue StandardError => error
      warn "Old photo files were not all deleted (#{error.class}); they are unused and harmless."
    end

    def reset_ids(model)
      connection = model.connection
      connection.reset_pk_sequence!(model.table_name) if connection.respond_to?(:reset_pk_sequence!)
    end
end
