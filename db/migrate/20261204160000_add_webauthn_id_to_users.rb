class AddWebauthnIdToUsers < ActiveRecord::Migration[8.1]
  # アプリの User を読むと、後の変更（検証や callback）でこの migration の挙動が変わる。
  class MigrationUser < ActiveRecord::Base
    self.table_name = "users"
  end

  def up
    add_column :users, :webauthn_id, :string
    MigrationUser.find_each { |user| user.update_columns(webauthn_id: SecureRandom.base58(36)) }
    change_column_null :users, :webauthn_id, false
    add_index :users, :webauthn_id, unique: true
  end

  def down
    remove_column :users, :webauthn_id
  end
end
