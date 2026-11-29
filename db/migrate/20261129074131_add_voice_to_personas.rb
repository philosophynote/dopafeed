class AddVoiceToPersonas < ActiveRecord::Migration[8.1]
  def change
    add_column :personas, :voice_model, :string
    add_column :personas, :voice_name, :string
    add_column :personas, :voice_credit, :string
  end
end
