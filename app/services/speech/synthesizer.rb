module Speech
  # 無償枠は回数で数えるので、まず全文を 1 回で頼み、長すぎて断られたときだけ割って頼み直す。
  # 断られたことはコメントに残し、押し直しでは全文を頼まずに割った分から頼む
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
      # 音源の規約の決まりを付けずに書いた文は、その声で読ませない
      raise NotSpeakable, "声の決まりなしで書いたコメント" unless comment.written_for_voice?

      # 設定の欠けで台帳だけ減っていかないよう、鍵と yml の値は記録の前に読む
      settings = Dopamine.settings.fetch(:speech)
      chunk_chars = settings.fetch(:chunk_chars)
      # 割る本数を抑え、Job が重複実行の錠の期限より長く走らないようにする
      raise NotSpeakable, "本文が長すぎる" if text.size > settings.fetch(:max_input_chars)

      client
      return chunked(persona, text, chunk_chars) if comment.speech_chunked?

      begin
        request(persona, text)
      rescue Client::Rejected
        raise if text.size <= chunk_chars

        comment.update!(speech_chunked: true)
        chunked(persona, text, chunk_chars)
      end
    end

    private

    attr_reader :comment, :budget

    def client
      @client ||= Client.new
    end

    def chunked(persona, text, chunk_chars)
      chunks = split(text, chunk_chars)
      budget.reserve!(model: persona.voice_model, count: chunks.size)
      Wav.concat(chunks.map { |chunk| speak(persona, chunk) })
    end

    def request(persona, text)
      budget.record!(model: persona.voice_model)
      Wav.concat([ speak(persona, text) ])
    end

    def speak(persona, text)
      client.speech(model: persona.voice_model, voice: persona.voice_name, input: text)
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
