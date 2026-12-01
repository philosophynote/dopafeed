module Speech
  # さくらの無償枠は月ごとなので、Claude の日次の台帳とは別に暦月で数える
  class Budget
    class Exhausted < StandardError; end

    attr_reader :limit

    def self.default_limit
      Dopamine.settings.dig(:speech, :monthly_call_limit)
    end

    def initialize(limit: self.class.default_limit)
      @limit = limit
    end

    def used_this_month
      SpeechCall.where(created_at: Time.current.all_month).count
    end

    def remaining
      [ limit - used_this_month, 0 ].max
    end

    def exhausted?
      remaining.zero?
    end

    def ensure_room!(count)
      raise Exhausted, "Speech monthly call limit reached (#{used_this_month}/#{limit})" if remaining < count
    end

    def record!(model:)
      reserve!(model: model, count: 1)
    end

    # 数えてから書く間に他のスレッドが入ると上限を超えるため、BEGIN IMMEDIATE の中で行う。
    # 割った分は送る前に本数分をまとめて取る。1 本ずつ取ると、並んだ Job が途中まで使って両方とも止まる
    def reserve!(model:, count:)
      SpeechCall.transaction do
        ensure_room!(count)
        now = Time.current
        SpeechCall.insert_all!(Array.new(count) { { model: model, created_at: now, updated_at: now } })
      end
    end
  end
end
