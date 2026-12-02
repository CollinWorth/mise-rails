# A planned recipe counts as cooked once its day is over, unless the cook says they didn't make it.
class AddSkippedToPlannedMeals < ActiveRecord::Migration[8.1]
  def change
    add_column :planned_meals, :skipped, :boolean, default: false, null: false
  end
end
