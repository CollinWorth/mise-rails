namespace :cutover do
  desc "Move everyone to Mise 2.0: reload from a fresh old Mise dump and keep what was made in Mise 2.0 since SINCE (DIR=fresh dump BEFORE=dump Mise 2.0 was loaded from SINCE=time [UPLOADS=path] [IMAGES=0] [CONFIRM=cutover])"
  task run: :environment do
    dir, before, since = ENV.values_at("DIR", "BEFORE", "SINCE")
    abort "Give DIR (fresh dump), BEFORE (the dump Mise 2.0 was first loaded from) and SINCE (when that load finished, e.g. 2026-11-13T03:30Z)" unless dir && before && since
    [ dir, before ].each { |path| abort "Not a folder: #{path}" unless File.directory?(path) }
    abort "This reloads the #{Rails.env} database. Run again with CONFIRM=cutover to go ahead." if Rails.env.production? && ENV["CONFIRM"] != "cutover"

    puts Cutover.new(dir, since: Time.zone.parse(since), before:, uploads: ENV["UPLOADS"], images: ENV["IMAGES"] != "0").run
  end
end
