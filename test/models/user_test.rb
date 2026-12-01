require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "a new user starts in light mode, with the default light and dark themes" do
    user = create_user
    assert_equal [ "light", Palette::DEFAULT_LIGHT, Palette::DEFAULT_DARK ], [ user.appearance, user.light_theme, user.dark_theme ]
  end

  test "only known appearances and themes are accepted, and each in its own mode" do
    user = create_user
    user.assign_attributes(appearance: "dark", light_theme: "meadow", dark_theme: "plum")
    assert user.valid?

    { appearance: "sepia", light_theme: "plum", dark_theme: "meadow" }.each do |attribute, value|
      user = create_user(name: "Other #{attribute}", email: "#{attribute}@example.com")
      user.public_send("#{attribute}=", value)
      assert_not user.valid?, "#{attribute} #{value}"
      assert_includes user.errors[attribute], "is not included in the list"
    end
  end

  test "a new account starts in light mode on Sunrise" do
    user = User.create!(name: "New", email_address: "new@example.com", password: "secret123")

    assert_equal [ "sunrise", "ember", "light" ], [ user.light_theme, user.dark_theme, user.appearance ]
    assert_equal "sunrise", Palette::DEFAULT_LIGHT
    assert_equal Palette::DEFAULT_LIGHT, User.column_defaults["light_theme"], "the database default and the constant agree"
    assert_equal Palette::DEFAULT_APPEARANCE, User.column_defaults["appearance"]
  end
end
