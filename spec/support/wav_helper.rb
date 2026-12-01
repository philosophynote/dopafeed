module WavHelper
  # 24kHz・16bit・モノラルの PCM。さくらの AI Engine が返す形に合わせる
  def wav_bytes(data, sample_rate: 24_000, extra_chunk: nil)
    fmt = [ 1, 1, sample_rate, sample_rate * 2, 2, 16 ].pack("vvVVvv")
    chunks = "fmt #{[ fmt.bytesize ].pack("V")}#{fmt}".b
    chunks << extra_chunk.b if extra_chunk
    chunks << "data#{[ data.bytesize ].pack("V")}".b << data.b
    "RIFF#{[ 4 + chunks.bytesize ].pack("V")}WAVE".b + chunks
  end
end

RSpec.configure { |config| config.include WavHelper }
