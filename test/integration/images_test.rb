require "test_helper"
require "rake"

class ImagesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "recipe photos are served directly and cached, not through expiring redirects" do
    recipe = attach_image create_recipe(create_user(name: "Maria"), name: "Toast")

    get recipe_path(recipe)
    src = css_select("img").first["src"]
    assert_match %r{/rails/active_storage/representations/proxy/}, src

    get src
    assert_response :success
    assert_equal "image/webp", response.media_type, "photos are served as WebP, which is much smaller"
    assert_includes response.headers["Cache-Control"], "immutable"
    assert_includes response.headers["Cache-Control"], "public"
  end

  test "a photo viewed again comes from the app's memory, not the storage bucket" do
    recipe = attach_image create_recipe(create_user(name: "Maria"), name: "Toast")
    get recipe_path(recipe)
    src = css_select("img").first["src"]
    get src # the first view makes the variant

    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) do
      get src
      first = response.body
      ActiveStorage::VariantRecord.last.image.blob.service.stub(:download, ->(*) { raise "went to storage" }) do
        get src
      end
      assert_response :success
      assert_equal first, response.body
      assert_equal "image/webp", response.media_type
      assert_includes response.headers["Cache-Control"], "immutable"
    end
  end

  test "the first photos on a page load eagerly and the rest wait until they scroll into view" do
    cook = create_user(name: "Maria")
    8.times { |n| attach_image create_recipe(cook, name: "Dish #{n}") }

    get discover_path
    loading = css_select("img").map { |img| img["loading"] }
    assert_equal %w[eager] * 6 + %w[lazy] * 2, loading
    assert css_select("img").all? { |img| img["width"].present? && img["height"].present? }, "sizes are set so the page doesn't jump as photos arrive"
  end

  test "the images:variants task prepares every photo's card and hero versions" do
    cook = create_user(name: "Maria")
    2.times { |n| attach_image create_recipe(cook, name: "Dish #{n}") }
    create_recipe(cook, name: "No photo")
    ActiveStorage::VariantRecord.delete_all

    Rails.application.load_tasks unless Rake::Task.task_defined?("images:variants")
    output, = capture_io { Rake::Task["images:variants"].execute }

    assert_includes output, "Prepared 2 photos."
    assert_equal 4, ActiveStorage::VariantRecord.count
  end

  test "a prepared version is the same one the photo's URL asks for, so it is found instead of made again" do
    recipe = attach_image create_recipe(create_user(name: "Maria"), name: "Toast")

    %i[card hero].each do |name|
      prepared = recipe.image.variant(name).variation
      asked_for = ActiveStorage::Variation.decode(prepared.key)
      assert_equal prepared.digest, asked_for.digest, "#{name} would be processed again on the first view"
    end
  end

  test "a newly attached photo gets its card and hero versions prepared right away" do
    recipe = create_recipe(create_user(name: "Maria"), name: "Toast")

    assert_enqueued_jobs 2, only: ActiveStorage::TransformJob do
      attach_image(recipe)
    end
  end
end
