require "net/http"

module Speech
  # 呼ぶのは決まった 1 つの宛先だけで、LLM の呼び出しの道具は読み上げを扱わないので、標準の Net::HTTP で送る
  class Client
    class Error < StandardError; end
    class Rejected < Error; end
    class TransientError < Error; end
    # 無償枠を使い切ったときも 429 が返り、待っても同じ月の内は通らないので、再試行の対象にしない
    class RateLimited < Error; end
    # Timeout::Error を継ぐと Net::HTTP の読み書きの時間切れと区別できなくなる
    class Deadline < StandardError; end

    ENDPOINT = URI("https://api.ai.sakura.ad.jp/v1/audio/speech")
    TRANSIENT_STATUSES = [ 408 ].freeze

    def initialize
      @token = ENV.fetch("SAKURA_AI_TOKEN")
      @timeout = Dopamine.settings.fetch(:speech).fetch(:timeout_seconds)
      @max_bytes = Dopamine.settings.fetch(:speech).fetch(:max_audio_bytes)
    end

    # 読み書きごとの待ちは少しずつ届くたびに延びるので、要求全体にも同じ秒数の期限を置く
    def speech(model:, voice:, input:)
      Timeout.timeout(timeout, Deadline) { post({ model: model, voice: voice.presence, input: input }.compact) }
    rescue Deadline
      raise TransientError, "接続エラー (時間切れ)"
    rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout
      raise TransientError, "接続エラー (タイムアウト)"
    rescue SocketError, SystemCallError, OpenSSL::SSL::SSLError, IOError
      raise TransientError, "接続エラー"
    end

    private

    attr_reader :token, :timeout, :max_bytes

    def post(payload)
      http = Net::HTTP.new(ENDPOINT.host, ENDPOINT.port)
      http.use_ssl = true
      http.open_timeout = http.read_timeout = http.write_timeout = timeout
      request = Net::HTTP::Post.new(ENDPOINT, "Authorization" => "Bearer #{token}", "Content-Type" => "application/json", "Accept" => "audio/wav")
      request.body = payload.to_json
      http.request(request) do |response|
        raise classify(response.code.to_i) unless response.is_a?(Net::HTTPSuccess)

        return read_limited(response)
      end
    end

    # 大きすぎる応答を読み切ると、つなぐときにさらに何倍も持つのでメモリが足りなくなる
    def read_limited(response)
      body = +"".b
      response.read_body do |part|
        body << part
        raise Error, "応答が大きすぎる" if body.bytesize > max_bytes
      end
      body
    end

    # 応答の文面は送った文を引用しうるので、失敗の理由には状態だけを残す
    def classify(status)
      message = "API エラー (HTTP #{status})"
      return TransientError.new(message) if status >= 500 || TRANSIENT_STATUSES.include?(status)
      return Rejected.new(message) if status == 400
      return RateLimited.new(message) if status == 429

      Error.new(message)
    end
  end
end
