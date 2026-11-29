RSpec.describe Speech::Wav do
  it "1 本ならそのまま返す" do
    wav = wav_bytes("\x01\x00\x02\x00")
    expect(described_class.concat([ wav ])).to eq(wav)
  end

  it "RIFF の宣言長が壊れた 1 本は、fmt と data から組み直して宣言長を正す（長さを信じるデコーダーでも鳴る）" do
    wav = wav_bytes("\x01\x00\x02\x00")
    broken = wav.dup.tap { |bytes| bytes[4, 4] = [ 0 ].pack("V") }

    expect(described_class.concat([ broken ])).to eq(wav)
  end

  it "同じ形式の WAV は音声の部分を順につなぎ、長さを書き直した 1 本にする" do
    joined = described_class.concat([ wav_bytes("\x01\x00"), wav_bytes("\x02\x00\x03\x00") ])

    expect(joined).to eq(wav_bytes("\x01\x00\x02\x00\x03\x00"))
  end

  it "fmt と data の間にある別の塊（LIST など）は捨ててつなぐ" do
    joined = described_class.concat([ wav_bytes("\x01\x00", extra_chunk: "LIST\x04\x00\x00\x00INFO"), wav_bytes("\x02\x00") ])

    expect(joined).to eq(wav_bytes("\x01\x00\x02\x00"))
  end

  it "標本化周波数などの形式が違う WAV はつながず Malformed" do
    expect { described_class.concat([ wav_bytes("\x01\x00"), wav_bytes("\x02\x00", sample_rate: 44_100) ]) }
      .to raise_error(Speech::Wav::Malformed)
  end

  it "WAV でないもの、data の無いもの、長さの合わないものは Malformed" do
    expect { described_class.concat([ "not a wav", wav_bytes("\x01\x00") ]) }.to raise_error(Speech::Wav::Malformed)
    expect { described_class.concat([ wav_bytes("\x01\x00")[0, 36], wav_bytes("\x01\x00") ]) }.to raise_error(Speech::Wav::Malformed)
    broken = wav_bytes("\x01\x00").sub("data\x02\x00\x00\x00".b, "data\xFF\x00\x00\x00".b)
    expect { described_class.concat([ broken, wav_bytes("\x01\x00") ]) }.to raise_error(Speech::Wav::Malformed)
  end

  it "1 本でも WAV でなければ Malformed（音声として保存しない）" do
    expect { described_class.concat([ "<html>error</html>" ]) }.to raise_error(Speech::Wav::Malformed)
  end
end
