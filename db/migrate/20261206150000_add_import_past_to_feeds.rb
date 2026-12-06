class AddImportPastToFeeds < ActiveRecord::Migration[8.1]
  def change
    add_column :feeds, :import_past, :boolean, null: false, default: false
  end
end
