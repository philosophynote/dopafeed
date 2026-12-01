class CreateSpeechCalls < ActiveRecord::Migration[8.1]
  def change
    create_table :speech_calls do |t|
      t.string :model, null: false
      t.timestamps
    end
    add_index :speech_calls, :created_at
  end
end
