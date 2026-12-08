class PersonaComment < ApplicationRecord
  belongs_to :article
  # 外した人のコメントも戻したときにまた出せるよう、人物の表とは外部キーで結ばず slug で引く
  belongs_to :persona, primary_key: :slug, inverse_of: false

  has_one_attached :speech

  validates :body, presence: true, allow_nil: true

  scope :by_enabled_personas, -> { joins(:persona).where(personas: { enabled: true }) }
  scope :written, -> { where.not(body: nil) }

  # 押したときに選んだ組を、取り直しや再読込でも同じ顔ぶれで出す。組は同じ時刻の shown_at で束ねる。
  # 組の人を外して欠けたときや記録を始める前の行は、乱数を使わず作った順に補う。
  # 読むたびに選び直すと、表示した組と押したときに照合する組が食い違う
  def self.lineup(article)
    saved = article.persona_comments.by_enabled_personas.includes(:persona).sort_by(&:id)
    shown_at = saved.filter_map(&:shown_at).max
    group = shown_at ? saved.select { |comment| comment.shown_at == shown_at } : []
    group + (saved - group).first([ Dopamine.settings.dig(:comments, :personas_shown) - group.size, 0 ].max)
  end

  # 押したときの組の人。外した人も含めるのは、外す前に描いた欄からの押下を古い押下と見分けないため
  def self.recorded_lineup(article)
    recorded_group(article).map(&:persona_id)
  end

  def self.recorded_group(article)
    shown_at = article.persona_comments.maximum(:shown_at)
    shown_at ? article.persona_comments.where(shown_at:).to_a : []
  end

  # 直前の組の人は、他の人で足りないときだけ使う（人物を外した後に欠けた組を出さないため）。
  # 書いている途中、失敗の順に新しく頼んだものを先に取り、作っている人が組から押し出されないようにする
  def self.pick(saved, except:)
    previous, rest = saved.partition { |comment| comment.persona_id.in?(except) }
    (ordered(rest) + ordered(previous)).first(Dopamine.settings.dig(:comments, :personas_shown))
  end

  def self.ordered(comments)
    unfinished, written = comments.partition { |comment| !comment.written? }
    unfinished.sort_by { |comment| [ UNFINISHED_ORDER.fetch(comment.state), -comment.updated_at.to_f ] } + written.shuffle
  end
  private_class_method :ordered

  UNFINISHED_ORDER = { writing: 0, waiting: 1, failed: 2 }.freeze
  private_constant :UNFINISHED_ORDER

  # 同時に流れる本文を並べて追うのは読みづらいので、欄に出ている組では一人ずつ書く。
  # 前の組の人を数えないのは、そこで止まった行は「もう一度」を出せず、利用者が直せないまま順番を止めるため。
  # 押した組の中で外した人は数える。書いている途中に戻すと組に戻り、次の人と二人同時に流れる。
  # 組の外の順番待ちを書かないのは、欄に出ない人に上限を使わないため
  def self.next_in_line(article)
    article.with_lock do
      shown = lineup(article)
      next if (shown + recorded_group(article)).any?(&:writing?)

      shown.find(&:waiting?)&.tap { |comment| comment.update!(queued_at: Time.current) }
    end
  end

  def state
    return :written if body?
    return :failed if failed_at? || stale?
    return :waiting if queued_at.nil?

    :writing
  end

  # Job が記録の前に止まると（旧版のワーカーが取った、プロセスが落ちたなど）、本文も失敗も書かれずに残る。
  # 頼み直せるよう、yml の秒数より古い書いている途中は失敗として扱う。鍵が無ければ扱いを変えない。
  # 順番待ちは前の人を待っているだけなので数えない
  def stale?
    after = Dopamine.settings.dig(:comments, :stale_after_seconds)
    after.present? && queued_at.present? && updated_at.present? && updated_at < after.seconds.ago
  end

  # 頼み直しは失敗の記録を消さずに頼んだ時刻を進めるので、新しい方で決める。
  # 添付の行が残ってファイルが無い（volume を失って DB だけ戻した）ときは、頼む前と同じく押せるようにする
  def speech_state
    return :ready if speech_available?
    return :none if speech_requested_at.nil? || speech.attached?
    return :failed if speech_failed_at && speech_failed_at >= speech_requested_at
    return :failed if speech_stale?

    :generating
  end

  def speech_available?
    speech.attached? && speech.blob.service.exist?(speech.blob.key)
  end

  # Job が失敗を記録する前に止まると、作っている途中のまま押せなくなる。鍵が無ければ扱いを変えない
  def speech_stale?
    after = Dopamine.settings.dig(:speech, :stale_after_seconds)
    after.present? && speech_requested_at < after.seconds.ago
  end

  # 記事は SQL で消すので、コメントの行が外部キーで消えても Active Storage の行とファイルは残る。
  # 添付の行は消す記事と同じトランザクションで消し、ファイルを消す Job はコミットの後に積むよう blob の id を返す
  def self.detach_speeches(article_ids)
    attachments = ActiveStorage::Attachment.where(name: "speech", record_type: name, record_id: where(article_id: article_ids).select(:id))
    blob_ids = attachments.pluck(:blob_id)
    attachments.delete_all
    blob_ids
  end

  def written? = state == :written
  def failed? = state == :failed
  def writing? = state == :writing
  def waiting? = state == :waiting
  def unfinished? = state.in?(%i[writing waiting])
end
