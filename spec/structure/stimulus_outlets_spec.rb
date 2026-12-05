RSpec.describe "Stimulus の outlet を使わない" do
  it "app/javascript・app/views・app/helpers に outlet の宣言も属性も無い" do
    files = Dir[Rails.root.join("app/javascript/**/*.js")] + Dir[Rails.root.join("app/views/**/*.erb")] + Dir[Rails.root.join("app/helpers/**/*.rb")]
    offenders = files.flat_map do |f|
      path = f.delete_prefix("#{Rails.root}/")
      File.foreach(f).with_index(1).filter_map do |line, no|
        "#{path}:#{no}" if line.match?(/static\s+outlets\b|[-_]outlet["'\s]*(=|:)/)
      end
    end
    expect(offenders).to be_empty, "outlet は行がつながるたびに文書全体を探し直し、未読が多いと一覧の描き替えが行数の二乗で重くなる。使う時に querySelectorAll で探せ:\n#{offenders.join("\n")}"
  end
end
