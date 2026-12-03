# New recipes start shared publicly (the box is ticked on the form). Existing recipes keep what they have.
class NewRecipesPublicByDefault < ActiveRecord::Migration[8.1]
  def change
    change_column_default :recipes, :public, from: false, to: true
  end
end
