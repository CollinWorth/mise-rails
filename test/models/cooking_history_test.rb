require "test_helper"

class CookingHistoryTest < ActiveSupport::TestCase
  setup do
    @cook = create_user(name: "Maria")
    @soup = create_recipe(@cook, name: "Soup")
  end

  def history = CookingHistory.new(@cook, @soup)
  def plan(days_ago, **attrs) = @cook.planned_meals.create!(recipe: @soup, date: Date.current - days_ago, **attrs)
  def tap(days_ago) = @cook.cookings.create!(recipe: @soup, cooked_on: Date.current - days_ago)

  test "a planned day counts as cooked once it's over, today's and future plans don't yet" do
    plan(10)
    plan(3)
    plan(0)
    plan(-2)

    assert_equal [ Date.current - 3, Date.current - 10 ], history.dates
    assert_equal Date.current - 3, history.last_on
  end

  test "a skipped plan doesn't count" do
    plan(3, skipped: true)
    assert_equal 0, history.count
  end

  test "tapping the button on a planned day, or the day before or after, counts once" do
    plan(5)
    tap(5)
    plan(10)
    tap(11)
    assert_equal [ Date.current - 5, Date.current - 11 ], history.dates
  end

  test "taps far from any plan and unplanned taps all count" do
    plan(10)
    tap(4)
    tap(1)
    assert_equal 3, history.count
  end

  test "the same recipe planned twice on one day is one dinner, and other cooks' plans are theirs" do
    plan(2)
    plan(2)
    other = create_user(name: "Sam")
    other.planned_meals.create!(recipe: @soup, date: Date.current - 4)
    assert_equal 1, history.count
  end
end
