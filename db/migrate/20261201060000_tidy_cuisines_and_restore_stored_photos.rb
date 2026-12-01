# One-time fixes after the move from old Mise (2026-11-30):
# - cuisines that came in as lists or keyword dumps are trimmed the way new recipes are (Recipe#tidy_cuisine);
# - four recipes had photos stored inside old Mise's database (/images/<id>), which the move couldn't download.
#   In production they are copied from the old server, which still runs; a recipe that already has a photo is left alone.
class TidyCuisinesAndRestoreStoredPhotos < ActiveRecord::Migration[8.1]
  OLD_SERVER = "https://mise-production-8fcb.up.railway.app"
  STORED_PHOTOS = {
    "Bean Dip" => "6b0ce4620f5971f190efbccd",
    "Crème Fraîche Recipe" => "6aeff2ad0f5971f190efbcc4",
    "Easy Blackcurrant Compote" => "6af9e5100f5971f190efbccc",
    "Caprese Gnocchi Sheet Pan Recipe" => "6af9d7170f5971f190efbcc6"
  }.freeze

  def up
    Recipe.where("cuisine LIKE '%,%' OR LENGTH(cuisine) > 40").find_each do |recipe|
      recipe.send(:tidy_cuisine)
      recipe.update_columns(cuisine: recipe.cuisine)
    end
    Recipe.where(name: "Bean Dip", cuisine: nil).update_all(cuisine: "Tex-Mex")

    return unless Rails.env.production?

    STORED_PHOTOS.each do |name, id|
      Recipe.where(name:).find_each do |recipe|
        next if recipe.image.attached?

        response = RemoteFetch.get("#{OLD_SERVER}/images/#{id}")
        type = response.content_type.to_s.split(";").first
        recipe.image.attach(io: StringIO.new(response.body), filename: "#{id}.#{type.split("/").last}", content_type: type)
        say "Photo restored for #{name}"
      rescue RemoteFetch::Refused, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError => error
        say "No photo for #{name}: #{error.message}"
      end
    end
  end

  def down; end
end
