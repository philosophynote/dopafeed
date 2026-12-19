RSpec.describe "AGENTS.md の規約" do
  let(:app) { Rails.root.join("app") }

  it "Claude API は app/services/claude/ の中からしか呼ばない" do
    offenders = Dir[app.join("**/*.rb")].reject { |f| f.include?("/services/claude/") }
                                        .select { |f| File.read(f).match?(/Anthropic::|ANTHROPIC_API_KEY|anthropic_api_key|provider:\s*:anthropic/) }
    expect(offenders).to be_empty, "Claude API の呼び出しは app/services/claude/ に移し、Job から呼べ:\n#{offenders.join("\n")}"
  end

  it "xAI（Grok）は app/services/comments/ の中からしか呼ばない" do
    offenders = Dir[app.join("**/*.rb")].reject { |f| f.include?("/services/comments/") }
                                        .select { |f| File.read(f).match?(/XAI_API_KEY|xai_api_key|provider:\s*:xai|PROVIDER\s*=\s*:xai/) }
    expect(offenders).to be_empty, "xAI の呼び出しは app/services/comments/ に移し、Job から呼べ:\n#{offenders.join("\n")}"
  end

  it "さくらの AI Engine（読み上げ）は app/services/speech/ の中からしか呼ばず、コントローラ・モデルからは Job 経由にする" do
    callers = Dir[app.join("**/*.rb")].reject { |f| f.include?("/services/speech/") }
                                      .select { |f| File.read(f).match?(/SAKURA_AI_TOKEN|api\.ai\.sakura\.ad\.jp/) }
    direct = Dir[app.join("{controllers,models}/**/*.rb")].select { |f| File.read(f).match?(/Speech::\w+\.(new|call|build)\b/) }
    expect(callers + direct).to be_empty, "読み上げの呼び出しは app/services/speech/ に移し、Job から呼べ:\n#{(callers + direct).join("\n")}"
  end

  it "Claude とコメントのサービスはコントローラ・モデルから直接呼ばない（Job 経由）" do
    offenders = Dir[app.join("{controllers,models}/**/*.rb")]
                  .select { |f| File.read(f).match?(/(Claude|Comments)::\w+\.(new|call|perform|build)\b/) }
    expect(offenders).to be_empty, "コントローラ・モデルから Claude:: / Comments:: のサービスを直接呼ぶな。app/jobs/ の Job に perform_later させよ:\n#{offenders.join("\n")}"
  end

  it "RubyLLM は app/judges/・app/services/judgments/・app/services/claude/・app/services/comments/ の中からしか呼ばず、コントローラ・モデルからは Job 経由にする" do
    callers = Dir[app.join("**/*.rb")].reject { |f| f.match?(%r{/(judges|services/judgments|services/claude|services/comments)/}) }
                                      .select { |f| File.read(f).match?(/RubyLLM|TYPESAFE_API_KEY/) }
    direct = Dir[app.join("{controllers,models}/**/*.rb")].select { |f| File.read(f).match?(/(Judgments::\w+|\w+Judge)\.(new|call|judge)\b/) }
    expect(callers + direct).to be_empty, "RubyLLM の呼び出しは app/services/judgments/（判定）、app/services/claude/（Claude）、app/services/comments/（コメント）に移し、Job から呼べ:\n#{(callers + direct).join("\n")}"
  end

  it "確率・秒数・本数の数字は config/dopamine.yml にだけ置く（app/ と lib/）" do
    pattern = /\b(probability|multiplier|min_total|reveal_duration|complete_after|daily_goal)\w*\s*[=:]\s*\d/i
    offenders = Dir[Rails.root.join("{app,lib}/**/*.rb")].select { |f| File.read(f).match?(pattern) }
    expect(offenders).to be_empty, "数字を config/dopamine.yml に移し、Rails.application.config_for(:dopamine) で読め:\n#{offenders.join("\n")}"
  end

  it "React や外部 JS フレームワークを持ち込まない" do
    offenders = Dir[Rails.root.join("app/javascript/**/*.js")].select { |f| File.read(f).match?(/from ["'](react|vue|svelte|preact)/) }
    expect(offenders).to be_empty, "Hotwire（Turbo + Stimulus）だけを使え:\n#{offenders.join("\n")}"
  end

  it "app/ と lib/ のコメントに工程・画面の語を書かない（ADR 0009）" do
    # 「ADR 0002」「1 回」「#{...}」「URL の /#top」は通す。行頭が # のコメントだけ見る（行末コメントと =begin は見ない）
    process = /\bUnit(?:\s*\d|\b)|陣|\bPR\b|\bIssue\b|(?<![\w\/])#\d/i
    screen = /画面/
    offenders = Dir[Rails.root.join("{app,lib}/**/*.rb")].flat_map do |f|
      path = f.delete_prefix("#{Rails.root}/")
      forbidden = path.match?(%r{\A(app/(models|services|jobs)|lib)/}) ? Regexp.union(process, screen) : process
      File.foreach(f).with_index(1).filter_map do |line, no|
        "#{path}:#{no}: #{line.strip}" if line.match?(/^\s*#/) && line.match?(forbidden)
      end
    end
    expect(offenders).to be_empty, "工程は Issue と PR に、画面名は app/views と docs/screens に書き、コメントには「なぜ」だけ残せ（ADR 0009）:\n#{offenders.join("\n")}"
  end

  it "422 は Rack の非推奨名 :unprocessable_entity でなく :unprocessable_content で書く（app/ と spec/）" do
    offenders = Dir[Rails.root.join("{app,spec}/**/*.rb")].reject { |f| f == __FILE__ }
                                                          .select { |f| File.read(f).include?(":unprocessable_entity") }
    expect(offenders).to be_empty, "Rack が旧名を消すと 500 になる。:unprocessable_content に置き換えよ:\n#{offenders.join("\n")}"
  end

  it "FeedFetcher と ArticleContentFetcher は app/jobs/ からだけ new する" do
    offenders = Dir[Rails.root.join("{app,lib}/**/*.rb")].reject { |f| f.include?("/app/jobs/") }
                                                          .select { |f| File.read(f).match?(/\b(FeedFetcher|ArticleContentFetcher)\.new\b/) }
    expect(offenders).to be_empty, "取得のサービスは Job から呼べ（失敗の記録と再試行は Job が持つ）。直接 new しているのは:\n#{offenders.join("\n")}"
  end
end
