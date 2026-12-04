module ChallengeRace
  # 全員が challenge を見つけるまで、消す手前で待たせる。見つけてから消すまでの間に別の消費が割り込む順を必ず作る
  # （入口で揃えるだけだと、GVL の下で 1 本ずつ見つけて消すまで走り切り、消した行数を見ない実装でも通ってしまう）
  def hold_challenge_deletion_until(count)
    barrier = Concurrent::CyclicBarrier.new(count)
    allow(WebauthnChallenge).to receive(:where).and_wrap_original do |original, *args, **kwargs|
      conditions = kwargs.presence || args.first
      barrier.wait(5) if conditions.is_a?(Hash) && conditions.key?(:id)
      original.call(*args, **kwargs)
    end
  end
end

RSpec.configure do |config|
  config.include ChallengeRace
end
