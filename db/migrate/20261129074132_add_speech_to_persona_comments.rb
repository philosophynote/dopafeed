class AddSpeechToPersonaComments < ActiveRecord::Migration[8.1]
  def change
    add_column :persona_comments, :written_for_voice, :boolean, default: false, null: false
    add_column :persona_comments, :speech_requested_at, :datetime
    add_column :persona_comments, :speech_failed_at, :datetime
    add_column :persona_comments, :speech_error, :string
    add_column :persona_comments, :speech_chunked, :boolean, default: false, null: false
  end
end
