# Recipe photos are small WebP variants (20-80 KB) that never change: their URL holds the variant's digest.
# Each one used to be fetched from the storage bucket on every view (~150 ms). Recent ones are now kept in the
# app's memory cache, so a repeat view is served straight away. Anything unusual falls back to the normal stream.
module PhotoMemoryCache
  MAX_BYTES = 1.megabyte

  def show
    blob = @representation.try(:image)&.blob
    return super unless blob && blob.byte_size <= MAX_BYTES

    http_cache_forever public: true do
      data = Rails.cache.fetch("photo/#{blob.key}", expires_in: 1.week) { blob.download }
      send_data data, type: blob.content_type, disposition: params[:disposition] || "inline", filename: blob.filename.to_s
    end
  end
end

Rails.application.config.to_prepare do
  ActiveStorage::Representations::ProxyController.prepend(PhotoMemoryCache) unless ActiveStorage::Representations::ProxyController < PhotoMemoryCache
end
