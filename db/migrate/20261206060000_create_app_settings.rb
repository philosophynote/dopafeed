class CreateAppSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :app_settings do |t|
      t.boolean :judgments_enabled, null: false, default: true
      t.timestamps
    end
  end
end
