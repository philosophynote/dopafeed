module PasskeyRace
  # 全員が鍵を消す SQL の手前に来るまで待たせる。数えてから消すまでの間に別の削除が割り込む順を必ず作る
  # （揃えて走らせるだけだと、GVL の下で 1 本ずつ数えて消すまで走り切り、数えてから消す実装でも通ってしまう）
  def hold_passkey_deletion_until(count)
    barrier = Concurrent::CyclicBarrier.new(count)
    connection = Passkey.lease_connection
    allow(connection).to receive(:delete).and_wrap_original do |original, *args, **kwargs|
      barrier.wait(5) if args[1].to_s.start_with?("Passkey ")
      original.call(*args, **kwargs)
    end
  end
end

RSpec.configure do |config|
  config.include PasskeyRace
end
