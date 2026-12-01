module Speech
  # 割って作った音声を 1 本で保存・再生するため、PCM の data 部だけをつなぐ。形式が揃っていなければ音が崩れるのでつながない。
  # 1 本でも組み直すのは、RIFF の宣言長が壊れた応答を、長さを信じるデコーダーでも鳴る形にするため
  module Wav
    class Malformed < StandardError; end

    def self.concat(wavs)
      parsed = wavs.map { |wav| parse(wav) }
      fmt = parsed.first.fetch(:fmt)
      raise Malformed, "WAV の形式が揃っていない" unless parsed.all? { |part| part.fetch(:fmt) == fmt }

      data = parsed.map { |part| part.fetch(:data) }.join
      body = "WAVE".b + chunk("fmt ", fmt) + chunk("data", data)
      "RIFF".b + [ body.bytesize ].pack("V") + body
    end

    def self.parse(wav)
      bytes = wav.b
      raise Malformed, "WAV ではない" unless bytes.start_with?("RIFF") && bytes.byteslice(8, 4) == "WAVE"

      chunks = {}
      offset = 12
      while offset + 8 <= bytes.bytesize
        id = bytes.byteslice(offset, 4)
        size = bytes.byteslice(offset + 4, 4).unpack1("V")
        raise Malformed, "WAV の長さが合わない" if offset + 8 + size > bytes.bytesize

        chunks[id] ||= bytes.byteslice(offset + 8, size)
        offset += 8 + size + (size.odd? ? 1 : 0)
      end
      raise Malformed, "WAV に fmt か data が無い" unless chunks.key?("fmt ") && chunks.key?("data")

      { fmt: chunks.fetch("fmt "), data: chunks.fetch("data") }
    end
    private_class_method :parse

    def self.chunk(id, payload)
      id.b + [ payload.bytesize ].pack("V") + payload + (payload.bytesize.odd? ? "\x00".b : "".b)
    end
    private_class_method :chunk
  end
end
