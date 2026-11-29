RSpec.describe Persona do
  it "db/seeds/personas.yml の 8 人はどれも検証を通る" do
    expect(seed_personas.map(&:name)).to eq(%w[織田信長 ヨシフ・スターリン 毛沢東 松岡修造 オットー・フォン・ビスマルク チンギス・ハン ドナルド・J・トランプ マーガレット・サッチャー])
  end

  it "enabled は有効な人だけを並び順（position、同じなら作った順）で返す" do
    early = create(:persona, position: 2)
    top = create(:persona, position: 1)
    create(:persona, position: 1, enabled: false)
    late = create(:persona, position: 2)

    expect(described_class.enabled).to eq([ top, early, late ])
  end

  it "slug は英小文字とハイフンで重ならず、色は #RRGGBB、名前・肩書き・人物像・口調の指示はどれも空にできない" do
    create(:persona, slug: "oda-nobunaga")

    expect(build(:persona, slug: "oda-nobunaga")).not_to be_valid
    expect(build(:persona, slug: "Oda_Nobunaga")).not_to be_valid
    expect(build(:persona, slug: "oda-")).not_to be_valid
    expect(build(:persona, color: "red")).not_to be_valid
    expect(build(:persona, color: "#12345G")).not_to be_valid
    %i[name title description system_prompt].each do |attr|
      expect(build(:persona, attr => " ")).not_to be_valid, attr.to_s
    end
  end

  it "名前・肩書き・色・人物像・口調の指示は前後の空白を落とす（中の改行は残す）" do
    persona = create(:persona, name: " 織田信長\n", system_prompt: "\n一行目\n二行目\n ")

    expect(persona).to have_attributes(name: "織田信長", system_prompt: "一行目\n二行目")
  end

  it "slug の重複は DB の一意制約でも止める" do
    create(:persona, slug: "oda-nobunaga")

    expect { build(:persona, slug: "oda-nobunaga").save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "slug を渡さずに作ると persona- と英小文字の乱数を振り、渡した slug はそのまま使う" do
    made = create(:persona, slug: nil)
    given = create(:persona, slug: "oda-nobunaga")

    expect(made.slug).to match(/\Apersona-[a-z]{8}\z/)
    expect(made).to be_valid
    expect(given.slug).to eq("oda-nobunaga")
  end

  it "position を渡さずに作ると今の最後の後ろに並び、表が空なら先頭になる。明示した 0 はそのまま使う" do
    expect(described_class.create!(attributes_for(:persona).except(:position)).position).to eq(0)

    create(:persona, position: 5)
    create(:persona, position: 2)

    expect(described_class.create!(attributes_for(:persona).except(:position)).position).to eq(6)
    expect(create(:persona, position: 0).position).to eq(0)
  end

  it "色を渡さずに作ると灰色 #6B7280 になる" do
    expect(described_class.new.color).to eq("#6B7280")
    expect(create(:persona, color: "#112233").color).to eq("#112233")
  end
end

RSpec.describe Persona, "#voiced?" do
  it "読み上げのモデルとクレジットの両方があるときだけ声を持つ。声の欄は空白なら空に戻す" do
    persona = build(:persona, voice_model: " tsumugi ", voice_name: "  ", voice_credit: "VOICEVOX:春日部つむぎ")
    persona.validate

    expect(persona).to be_voiced
    expect(persona).to have_attributes(voice_model: "tsumugi", voice_name: nil)
    expect(build(:persona, voice_model: "tsumugi", voice_credit: "")).not_to be_voiced
    expect(build(:persona, voice_model: nil, voice_credit: "VOICEVOX:春日部つむぎ")).not_to be_voiced
  end

  it "モデルだけ入れてクレジットが空の保存は通さない（規約のクレジットを出せない声を作らない）" do
    persona = build(:persona, voice_model: "tsumugi", voice_credit: nil)
    expect(persona).not_to be_valid
    expect(persona.errors[:voice_credit]).to be_present
  end
end

RSpec.describe Persona, "声の書き換え" do
  let(:persona) { create(:persona, voice_model: "tsumugi", voice_name: "normal", voice_credit: "VOICEVOX:春日部つむぎ") }
  let(:comment) { create(:article).persona_comments.create!(persona_id: persona.slug, body: "本文", written_for_voice: true, speech_requested_at: 1.hour.ago) }

  before { comment.speech.attach(io: StringIO.new(wav_bytes("\x01\x00")), filename: "speech.wav", content_type: "audio/wav") }

  it "モデルか声を替えると、前の声で作った音声を消す（鳴る声と出すクレジットを食い違わせない）" do
    expect { perform_enqueued_jobs { persona.update!(voice_name: "sexy") } }.to change(ActiveStorage::Blob, :count).by(-1)
    expect(comment.reload.speech).not_to be_attached
  end

  it "声を替えたら、頼んだ・失敗した印も外し、次に押すとすぐ新しい声で作れる（作っている途中のまま止めない）" do
    comment.update!(speech_failed_at: 30.minutes.ago, speech_error: "API エラー (HTTP 500)")
    perform_enqueued_jobs { persona.update!(voice_model: "tsumugi-2") }
    expect(comment.reload).to have_attributes(speech_requested_at: nil, speech_failed_at: nil, speech_error: nil, speech_state: :none)
  end

  it "クレジットや口調だけの書き換えでは音声を残す" do
    expect { perform_enqueued_jobs { persona.update!(voice_credit: "VOICEVOX: 春日部つむぎ", title: "新しい肩書き") } }.not_to change(ActiveStorage::Blob, :count)
  end
end
