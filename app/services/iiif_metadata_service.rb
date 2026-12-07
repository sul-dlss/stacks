# frozen_string_literal: true

# Fetch metadata from the remote IIIF server
class IiifMetadataService
  V3_CONTEXT = 'http://iiif.io/api/image/3/context.json'

  attr_reader :canonical_url

  # @param stacks_file [StacksFile]
  # @param canonical_url [String]
  # @param base_uri [String] base path to the IIIF server
  def initialize(stacks_file:, canonical_url:, base_uri: Settings.imageserver.base_uri)
    identifier = stacks_file.cantaloupe_identifier
    @url = IIIF::Image::URI.new(identifier:, base_uri:).to_s
    @canonical_url = canonical_url
  end

  # Get the metadata from the remote server and rewrite the tile size if required.
  # The response may be either IIIF Image API version 2 or 3, depending on the image server.
  # @param tile_size [Integer,NilClass] force the tile size to this unless it's nil
  # @return [Hash] a data structure representing the IIIF info response
  def fetch(tile_size)
    json.deep_dup.tap do |updated|
      resize_tiles(updated, tile_size) if tile_size
      add_full_size(updated)
    end
  end

  # @return [Integer] the major version of the IIIF Image API the image server responded with
  def api_version
    Array(json['@context']).include?(V3_CONTEXT) ? 3 : 2
  end

  def image_width
    json.fetch('width')
  end

  def image_height
    json.fetch('height')
  end

  private

  # @return [String] the IIIF info response
  def retrieve
    handle_response(connection.get(@url))
  end

  def connection
    Faraday.new({ headers: { user_agent: Settings.user_agent },
                  request: { open_timeout: 15, read_timeout: 5.minutes.to_i } }) do |conn|
      conn.request :retry, max: 2, interval: 0.5, interval_randomness: 0.5, backoff_factor: 2, max_interval: 1,
                           exceptions: [Faraday::ConnectionFailed, Faraday::TimeoutError]
    end
  end

  def handle_response(response)
    case response.status
    when 200
      response.body
    when 503
      raise Stacks::ImageServerUnavailable, "Unable to reach image server (503 Service Unavailable) for #{@url}."
    when 502
      raise Stacks::ImageServerBadGateway, "Unable to reach image server (502 Bad Gateway) for #{@url}."
    else
      raise Stacks::RetrieveMetadataError, "There was a problem fetching #{@url}. Server returned #{response.status}"
    end
  end

  def json
    @json ||= Rails.cache.fetch(cache_key, expires_in: 5.minutes) do
      retrieved_json = retrieve
      JSON.parse(retrieved_json).tap do |data|
        # Version 3 uses 'id' rather than '@id'
        data[data.key?('id') ? 'id' : '@id'] = @canonical_url
      end
    rescue JSON::ParserError => e
      raise Stacks::UnexpectedMetadataResponseError, "There was a problem fetching #{@url}. #{e}: #{retrieved_json}"
    end
  end

  # Some image servers (e.g. Persimmon) omit the optional 'tiles' field for images smaller than their tile size.
  # Restricted users can only see the full resolution through small tiles, so advertise them anyway.
  def resize_tiles(info, tile_size)
    tiles = info.fetch('tiles') { info['tiles'] = [{ 'scaleFactors' => scale_factors(info, tile_size) }] }
    tiles.first['height'] = tile_size
    tiles.first['width'] = tile_size
  end

  # @return [Array<Integer>] powers of two, until a single tile covers the whole image
  def scale_factors(info, tile_size)
    longest_side = [info.fetch('width'), info.fetch('height')].max
    factors = [1]
    factors << (factors.last * 2) while longest_side > tile_size * factors.last
    factors
  end

  # Add a full size for parity with our Djatoka implementation,
  # because some image servers (e.g. Cantaloupe's v2 endpoint) don't provide it
  # or omit the optional 'sizes' field entirely
  def add_full_size(info)
    full = { 'width' => info.fetch('width'), 'height' => info.fetch('height') }
    sizes = info.fetch('sizes') { info['sizes'] = [] }
    sizes.push(full) unless sizes.any? { |size| size.slice('width', 'height') == full }
  end

  def cache_key
    "iiif_metadata/#{Digest::SHA256.hexdigest(@url)}"
  end
end
