class AddQueuedAtToPersonaComments < ActiveRecord::Migration[8.1]
  def up
    add_column :persona_comments, :queued_at, :datetime
    # 入れる前に積んだ書いている途中の行は Job が走っているので、順番待ちに見せない
    execute "UPDATE persona_comments SET queued_at = updated_at WHERE body IS NULL"
  end

  def down
    remove_column :persona_comments, :queued_at
  end
end
