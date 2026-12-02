# How often a cook has made a recipe: every "I cooked this" tap, plus every day it was planned once that day is over (unless
# they said they didn't make it). A tap within a day of a planned day is that plan, cooked a night early or late, so it
# only counts once.
class CookingHistory
  NEARBY_DAYS = 1

  def initialize(user, recipe)
    @user = user
    @recipe = recipe
  end

  # Newest first.
  def dates
    @dates ||= begin
      taps = @user.cookings.where(recipe: @recipe).pluck(:cooked_on)
      plans = @user.planned_meals.where(recipe: @recipe, skipped: false, date: ...Date.current).distinct.pluck(:date)
      (taps + plans.reject { |day| taps.any? { |tap| (tap - day).abs <= NEARBY_DAYS } }).sort.reverse
    end
  end

  def count = dates.size
  def last_on = dates.first
end
