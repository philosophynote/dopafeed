RSpec.describe Article, type: :model do
  it "url は http(s) だけ（リンク先になるので javascript: などを通さない）" do
    expect(build(:article, url: "https://example.com/ok")).to be_valid
    expect(build(:article, url: "javascript:alert(1)")).not_to be_valid
    expect(build(:article, url: "ftp://example.com/x")).not_to be_valid
  end

  it "feed, title, url が必須" do
    article = Article.new
    expect(article).not_to be_valid
    expect(article.errors[:feed]).to include("must exist")
    expect(article.errors[:title]).to include("can't be blank")
    expect(article.errors[:url]).to include("can't be blank")
  end

  it "url は一意" do
    existing = create(:article)
    dup = Article.new(feed: existing.feed, title: "別名", url: existing.url)
    expect(dup).not_to be_valid
    expect(dup.errors[:url]).to include("has already been taken")
  end

  it "[feed_id, guid] は DB で一意（guid nil は複数可）" do
    feed = create(:feed)
    create(:article, feed: feed, guid: "g-1")
    expect { create(:article, feed: feed, guid: "g-1") }.to raise_error(ActiveRecord::RecordNotUnique)
    expect { create(:article, guid: "g-1") }.not_to raise_error
    expect { create_list(:article, 2, feed: feed, guid: nil) }.not_to raise_error
  end

  it "summary が無くても保存できる（要約は Unit 4 の Job が付ける）" do
    expect(build(:article, :unsummarized)).to be_valid
  end

  it "content, guid, liked_at, bookmarked_at は無くてもよい（Unit 3 以降が埋める）" do
    article = build(:article)
    expect(article).to be_valid
    expect(article.content).to be_nil
    expect(article.guid).to be_nil
    expect(article).not_to be_saved
  end

  describe "unread / read" do
    let!(:read) { create(:article, :read) }
    let!(:opened) { create(:article, :opened) }
    let!(:untouched) { create(:article) }
    let!(:dismissed) { create(:article, :dismissed) }
    let!(:bookmarked) { create(:article, :bookmarked) }

    it "unread は完読した記事・興味なしの記事・保存した記事を除く。開いただけの記事は未読のまま（出目は Reading に残る）" do
      expect(Article.unread).to contain_exactly(opened, untouched)
    end

    it "read は完読した記事だけ（興味なしと保存は読んでいない）" do
      expect(Article.read).to contain_exactly(read)
    end
  end

  describe "dismiss! / undismiss!" do
    let(:at) { Time.zone.local(2026, 10, 20, 12) }

    it "dismiss! は時刻を残して未読から外し、undismiss! で未読に戻る" do
      article = create(:article)

      article.dismiss!(at: at)
      expect(article.reload).to be_dismissed
      expect(article.dismissed_at).to eq(at)
      expect(Article.unread).not_to include(article)

      article.undismiss!
      expect(article.reload).not_to be_dismissed
      expect(Article.unread).to include(article)
    end

    it "二度目の dismiss! は最初の時刻を保つ（二重送信で記録を動かさない）" do
      article = create(:article, :dismissed)
      first = article.dismissed_at

      article.dismiss!(at: at)

      expect(article.reload.dismissed_at).to eq(first)
    end

    it "開いたが未完の記事を興味なしにしても、Reading（出目と滞在）は残りカードにはならない" do
      article = create(:article, :opened)

      expect { article.dismiss!(at: at) }.not_to change(Reading, :count)
      expect(article.reading.reload).not_to be_completed
      expect(Article.unread).not_to include(article)
    end
  end

  describe "bookmark! / unbookmark!" do
    let(:at) { Time.zone.local(2026, 10, 20, 12) }

    it "bookmark! は時刻を残して未読から外し、unbookmark! で未読に戻る" do
      article = create(:article)

      article.bookmark!(at: at)
      expect(article.reload).to be_bookmarked
      expect(article.bookmarked_at).to eq(at)
      expect(Article.unread).not_to include(article)

      article.unbookmark!
      expect(article.reload).not_to be_bookmarked
      expect(Article.unread).to include(article)
    end

    it "二度目の bookmark! は最初の時刻を保つ（二重送信で並び順を動かさない）" do
      article = create(:article, :bookmarked)
      first = article.bookmarked_at

      article.bookmark!(at: at)

      expect(article.reload.bookmarked_at).to eq(first)
    end

    it "開いたが未完の記事を保存しても Reading（出目と滞在）は残り、読了にもカードにもならない" do
      article = create(:article, :opened)

      expect { article.bookmark!(at: at) }.not_to change(Reading, :count)
      expect(article.reading.reload).not_to be_completed
      expect(Article.read).not_to include(article)
    end

    it "完読した記事を保存しても読了のまま（保存は読んだかどうかを変えない）" do
      article = create(:article, :read)

      article.bookmark!(at: at)

      expect(Article.read).to include(article)
    end
  end

  it "bookmarked は保存した記事だけを、保存した新しい順に並べる（いいねだけの記事は入らない）" do
    older = create(:article, bookmarked_at: Time.zone.local(2026, 10, 1, 9), published_at: Time.zone.local(2026, 10, 5, 9))
    newer = create(:article, bookmarked_at: Time.zone.local(2026, 10, 3, 9), published_at: Time.zone.local(2026, 9, 1, 9))
    create(:article, :liked)
    create(:article)

    expect(Article.bookmarked.to_a).to eq([ newer, older ])
  end

  it "awaiting_summary は「読む」で行（Reading）ができ、要約も失敗も無く、本文取得を試した記事だけ（取得に失敗した記事は含む）" do
    waiting = create(:article, :awaiting_summary, :opened)
    failed_fetch = create(:article, :awaiting_summary, :opened, content_error: "本文を抽出できません")
    create(:article, :awaiting_summary)
    create(:article, :awaiting_summary, :opened, summary: "・a\n・b\n・c")
    create(:article, :awaiting_summary, :opened, summary_failed_at: Time.current, summary_error: "本文が空")
    create(:article, :unsummarized, :opened)

    expect(Article.awaiting_summary).to contain_exactly(waiting, failed_fetch)
  end

  it "saved は liked_at か bookmarked_at のある記事" do
    liked = create(:article, :liked)
    bookmarked = create(:article, :bookmarked)
    plain = create(:article)

    expect(Article.saved).to contain_exactly(liked, bookmarked)
    expect(liked).to be_saved
    expect(bookmarked).to be_saved
    expect(plain).not_to be_saved
  end

  it "newest_first は published_at の新しい順" do
    oldest = create(:article, published_at: Time.zone.local(2026, 10, 1, 9))
    newest = create(:article, published_at: Time.zone.local(2026, 10, 3, 9))
    middle = create(:article, published_at: Time.zone.local(2026, 10, 2, 9))

    expect(Article.newest_first.to_a).to eq([ newest, middle, oldest ])
  end

  describe "sorted_by" do
    let!(:dated_old) { create(:article, title: "公開 12/1・取り込み 12/4", published_at: Time.zone.local(2026, 12, 1, 9), created_at: Time.zone.local(2026, 12, 4, 9)) }
    let!(:undated) { create(:article, title: "公開なし・取り込み 12/2", published_at: nil, created_at: Time.zone.local(2026, 12, 2, 9)) }
    let!(:dated_new) { create(:article, title: "公開 12/3・取り込み 12/3", published_at: Time.zone.local(2026, 12, 3, 9), created_at: Time.zone.local(2026, 12, 3, 9)) }

    it "投稿日で並べると、公開日時の無い記事は取り込んだ時刻の位置に入る" do
      expect(Article.sorted_by(:posted, :desc)).to eq([ dated_new, undated, dated_old ])
      expect(Article.sorted_by(:posted, :asc)).to eq([ dated_old, undated, dated_new ])
    end

    it "取り込みで並べると、公開日時に関わらず取り込んだ時刻の順" do
      expect(Article.sorted_by(:created, :desc)).to eq([ dated_old, dated_new, undated ])
      expect(Article.sorted_by(:created, :asc)).to eq([ undated, dated_new, dated_old ])
    end

    it "並べる値が同じ記事は id を同じ向きで並べる" do
      twin = create(:article, published_at: dated_new.published_at, created_at: dated_new.created_at)

      expect(Article.sorted_by(:posted, :desc).first(2)).to eq([ twin, dated_new ])
      expect(Article.sorted_by(:posted, :asc).last(2)).to eq([ dated_new, twin ])
    end

    it "知らない基準・向きを渡すと ArgumentError" do
      expect { Article.sorted_by(:title, :desc) }.to raise_error(ArgumentError)
      expect { Article.sorted_by(:posted, "desc; DROP TABLE articles") }.to raise_error(ArgumentError)
    end
  end

  it "記事を消すと読了も消える" do
    article = create(:article, :read)
    expect { article.destroy! }.to change(Reading, :count).by(-1)
  end

  describe "next_unread_after" do
    let(:at) { Time.zone.local(2026, 10, 20, 12) }

    it "published_at が古い方の未読を 1 本返し、完読・興味なし・保存は飛ばす" do
      current = create(:article, published_at: at)
      older = create(:article, published_at: at - 1.hour)
      create(:article, :read, published_at: at - 30.minutes)
      create(:article, :dismissed, published_at: at - 15.minutes)
      create(:article, :bookmarked, published_at: at - 10.minutes)
      create(:article, published_at: at + 1.hour)

      expect(Article.next_unread_after(current)).to eq(older)
      expect(Article.next_unread_after(older)).to be_nil
    end

    it "同時刻なら id の小さい方へ進む" do
      first = create(:article, published_at: at)
      second = create(:article, published_at: at)
      expect(Article.next_unread_after(second)).to eq(first)
      expect(Article.next_unread_after(first)).to be_nil
    end

    it "published_at の無い記事は日付のある記事の後に、id の降順で続く" do
      dated = create(:article, published_at: at)
      undated_old = create(:article, published_at: nil)
      undated_new = create(:article, published_at: nil)

      expect(Article.next_unread_after(dated)).to eq(undated_new)
      expect(Article.next_unread_after(undated_new)).to eq(undated_old)
      expect(Article.next_unread_after(undated_old)).to be_nil
    end
  end
end
