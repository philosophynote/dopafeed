module Speech
  # 無償枠は回数で数えるので、まず全文を 1 回で頼み、長すぎて断られたときだけ割って頼み直す
  class Synthesizer
    class NotSpeakable < StandardError; end

    SENTENCE_END = /(?<=[。！？!?\n])/

    def initialize(comment, budget: Budget.new, client: nil)
      @comment = comment
      @budget = budget
      @client = client
    end

    def call
      persona = comment.persona
      text = comment.body.to_s.strip
      raise NotSpeakable, "声を持たない人物" unless persona.voiced?
      raise NotSpeakable, "本文が無い" if text.empty?

      # 設定の欠けで台帳だけ減っていかないよう、鍵と yml の値は記録の前に読む
      chunk_chars = Dopamine.settings.fetch(:speech).fetch(:chunk_chars)
      client
      begin
        request(persona, text)
      rescue Client::Rejected
        chunks = split(text, chunk_chars)
        raise if chunks.one?

        budget.ensure_room!(chunks.size)
        Wav.concat(chunks.map { |chunk| request(persona, chunk) })
      end
    end

    private

    attr_reader :comment, :budget

    def client
      @client ||= Client.new
    end

    def request(persona, text)
      budget.record!(model: persona.voice_model)
      wav = client.speech(model: persona.voice_model, voice: persona.voice_name, input: text)
      Wav.concat([ wav ])
    end

    # 文の途中で切ると抑揚が崩れるので文の切れ目で詰め、1 文が長すぎるときだけ字数で切る
    def split(text, limit)
      text.split(SENTENCE_END).map(&:strip).reject(&:empty?)
          .flat_map { |sentence| sentence.scan(/.{1,#{limit}}/m) }
          .each_with_object([]) do |sentence, chunks|
            if chunks.any? && chunks.last.size + sentence.size <= limit
              chunks.last << sentence
            else
              chunks << sentence.dup
            end
          end
    end
  end
end
