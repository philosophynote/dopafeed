class AddSpeechToPersonaComments < ActiveRecord::Migration[8.1]
  def change
    add_column :persona_comments, :speech_requested_at, :datetime
    add_column :persona_comments, :speech_failed_at, :datetime
    add_column :persona_comments, :speech_error, :string
  end
end
