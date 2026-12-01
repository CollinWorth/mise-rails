require "vips"

# The Mise logo (four letter tiles, "m i / s e", in the brand's sunset colors) lives here, and every icon is drawn from it:
#   bin/rails icons:generate
# Change the colors or the letters below, run the task, and commit what it writes to public/ (OUTPUT=dir writes elsewhere).
# The letters use URW Gothic (in the dev image); icon.svg falls back to similar fonts on the visitor's device.
namespace :icons do
  FONT = "'URW Gothic', 'Avenir Next', Futura, 'Century Gothic', Helvetica, Arial, sans-serif"
  CREAM = "#f7efe2"
  TILES = [ [ "m", "#e2583a" ], [ "i", "#3e2117" ], [ "s", "#f8c540" ], [ "e", "#f08a3c" ] ].freeze

  # backdrop: nil keeps it transparent (browsers, Android); iOS needs a solid one or it fills the gaps with black.
  # inset: space around the tiles (phones crop maskable icons to a circle, so those need more).
  def logo(backdrop: nil, inset: 8)
    tile = (512 - 2 * inset - 14) / 2
    tiles = TILES.each_with_index.map do |(letter, color), i|
      x = inset + (i % 2) * (tile + 14)
      y = inset + (i / 2) * (tile + 14)
      %(<rect x="#{x}" y="#{y}" width="#{tile}" height="#{tile}" rx="#{(tile * 0.11).round}" fill="#{color}"/>) +
        %(<text x="#{x + tile / 2}" y="#{(y + tile * 0.76).round}" text-anchor="middle" font-family="#{FONT}" font-weight="700" font-size="#{(tile * 0.84).round}" fill="#{CREAM}">#{letter}</text>)
    end
    <<~SVG.squish
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">
        #{%(<rect width="512" height="512" fill="#{backdrop}"/>) if backdrop}#{tiles.join}
      </svg>
    SVG
  end

  def png(svg, size) = Vips::Image.svgload_buffer(svg, scale: size / 512.0).write_to_buffer(".png")

  desc "Draw the logo and write the favicon, iPhone, and app icons to public/"
  task generate: :environment do
    # Rails tells libvips not to open SVGs (they can be hostile when uploaded); this one is our own, so allow it just here.
    Vips.block_untrusted(false)
    public = Pathname(ENV.fetch("OUTPUT", Rails.root.join("public").to_s))
    public.mkpath
    rounded = logo
    square = logo(backdrop: CREAM, inset: 40)
    maskable = logo(backdrop: CREAM, inset: 92) # keeps the tiles inside the circle phones crop app icons to

    files = {
      "icon.svg" => rounded,
      "icon.png" => png(rounded, 512),
      "icon-192.png" => png(rounded, 192),
      "icon-maskable-512.png" => png(maskable, 512),
      "apple-touch-icon.png" => png(square, 180),
      "favicon-32.png" => png(rounded, 32)
    }
    ico = png(rounded, 48) # an .ico can hold a PNG, which every current browser reads
    files["favicon.ico"] = [ 0, 1, 1 ].pack("vvv") + [ 48, 48, 0, 0, 1, 32, ico.bytesize, 22 ].pack("CCCCvvVV") + ico

    files.each { |name, data| public.join(name).binwrite(data) }
    puts "Wrote #{files.keys.to_sentence}."
  ensure
    Vips.block_untrusted(true)
  end
end
