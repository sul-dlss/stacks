# frozen_string_literal: true

# Performs a GET request and streams the response body chunk by chunk, so large responses
# (e.g. images) aren't buffered in memory. Calling #status runs the request until the
# headers and the first chunk of the body have arrived; iterating #each reads the rest.
class StreamingResponse
  include Enumerable

  # @param connection [Faraday::Connection]
  # @param url [String]
  def initialize(connection, url)
    @streaming = false
    @fiber = Fiber.new do
      connection.get(url) do |req|
        req.options.context = { streaming_response: self }
        req.options.on_data = proc do |chunk, _received_bytes, env|
          @status ||= env.status
          @streaming = true
          Fiber.yield chunk
        end
      end
      nil
    end
  end

  # @return [Boolean] true once any of the body has been handed to the caller, after which
  #   the request must not be retried (it would send the body again)
  def streaming?
    @streaming
  end

  # @return [Integer] the HTTP status of the response
  def status
    @first_chunk = @fiber.resume unless defined?(@first_chunk)
    @status
  end

  def body
    self
  end

  # Yields the response body in chunks as they're read from the server
  def each
    status
    yield @first_chunk if @first_chunk
    while @fiber.alive? && (chunk = @fiber.resume)
      yield chunk
    end
  end

  # Called by Rack when the response is finished (or the client disconnected), to stop reading
  # from the server and close the connection.
  def close
    @fiber.kill if @fiber.alive?
  end
end
