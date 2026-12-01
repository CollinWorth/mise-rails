# Mise starts in light mode on Sunrise. Accounts still on the old default (follow the device) move to light too;
# nobody had picked that on purpose, since it was the starting value. Dark themes are left alone.
class DefaultLightSunrise < ActiveRecord::Migration[8.1]
  def up
    change_column_default :users, :appearance, from: "auto", to: "light"
    change_column_default :users, :light_theme, from: "lagoon", to: "sunrise"
    execute "UPDATE users SET appearance = 'light' WHERE appearance = 'auto'"
  end

  def down
    change_column_default :users, :appearance, from: "light", to: "auto"
    change_column_default :users, :light_theme, from: "sunrise", to: "lagoon"
  end
end
