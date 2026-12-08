class CommentsController < ApplicationController
  before_action :require_comments_settings
  before_action :set_article

  # 欄は書いている途中なら購読がつながるたびにここで取り直す。積む連鎖が切れて（積んだ直後にプロセスが落ちた、
  # 入れ替え中に旧版の worker が取った）書いている人のいない順番待ちが残っても、ここで次の人を積んで戻す
  def show
    Comments::CommentPersonaJob.start_next(@article)
  end

  def create
    # SQLite の書き込みトランザクションは 1 本ずつ走るので、二つのタブから同時に押しても組を選ぶのは片方ずつ
    PersonaComment.transaction do
      # 押したときの組が記録した組とも今描く組とも違えば、再送か別のタブで先に替わった後なので、もう一組は作らない。
      # 組を記録する前の記事は、押したときの組と比べる記録が無いのでそのまま受ける
      recorded = PersonaComment.recorded_lineup(@article)
      next if recorded.any? && [ recorded, PersonaComment.lineup(@article).map(&:persona_id) ].none? { |lineup| lineup.sort == except.sort }

      choose_lineup
    end
    # Job は行を書き終えてから積む。トランザクションの中で積むと、走った Job がまだ無い行を探す。
    # 新しく作った人がいなくても呼ぶのは、組み替えた組に前に順番が来なかった人がいれば書き始めるため
    Comments::CommentPersonaJob.start_next(@article)

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace(helpers.dom_id(@article, :comments_box), partial: "comments/box",
                                                                                           locals: { article: @article })
      end
      format.html { redirect_to article_comments_path(@article) }
    end
  end

  def retry
    comment = @article.persona_comments.find(params[:persona_comment_id])
    # 外した人は欄に出さないので、頼み直して上限を使わない
    if comment.persona.enabled? && !helpers.comments_budget_exhausted?
      # 二度押しで 2 本積むと、1 本目が再試行を待つ間に 2 本目が同じ人に払うので、戻すのは失敗を見た 1 回だけ
      reset = comment.with_lock { comment.failed? && comment.update!(failed_at: nil, error: nil, queued_at: nil, updated_at: Time.current) }
    end
    # 応答でカードを返すと、先に終わった Job の失敗のカードを後から届いた応答が上書きしうる。
    # 同じ購読に Job より先に送れば、届く順が書いた順になる。すぐ書き始めた人のカードは積む前に送ってあり、
    # 続けて順番待ちのカードを送ると、近い知らせは届く順が入れ替わりうるので送らない
    started = Comments::CommentPersonaJob.start_next(@article) if reset
    Comments::CommentPersonaJob.safe_broadcast(comment) unless started == comment

    respond_to do |format|
      format.turbo_stream { head :no_content }
      format.html { redirect_to article_comments_path(@article) }
    end
  end

  private

  def require_comments_settings
    head :not_found unless helpers.comments_enabled?
  end

  def except
    params[:except].to_s.split(",")
  end

  # 上限で組み替える人もいなければ、今の組を残して上限を出す。押すたびに同じ組とボタンが出ると押し続けてしまう
  def choose_lineup
    candidates = Persona.enabled.where.not(slug: @article.persona_comments.select(:persona_id)).to_a
    # 残りの回数を超えて枠を作ると、上限で失敗すると分かっている枠が並ぶ
    count = [ Dopamine.settings.dig(:comments, :personas_shown), helpers.comments_budget_remaining ].min
    requested = candidates.sample(count).map { |persona| @article.persona_comments.create!(persona_id: persona.slug) }

    saved = @article.persona_comments.by_enabled_personas.includes(:persona).to_a
    return if candidates.any? && requested.empty? && saved.all? { |comment| comment.persona_id.in?(except) }

    PersonaComment.where(id: PersonaComment.pick(saved, except:).map(&:id)).update_all(shown_at: Time.current)
  end

  def set_article
    @article = Article.find(params[:article_id])
  end
end
