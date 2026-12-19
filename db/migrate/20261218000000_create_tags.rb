class CreateTags < ActiveRecord::Migration[8.1]
  def change
    create_table :tags do |t|
      t.string :name, null: false
      t.string :key, null: false
      t.timestamps
    end
    add_index :tags, :key, unique: true

    create_table :article_tags do |t|
      t.references :article, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :tag, null: false, foreign_key: { on_delete: :cascade }
      t.datetime :created_at, null: false
    end
    add_index :article_tags, %i[article_id tag_id], unique: true
  end
end
