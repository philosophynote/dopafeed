class CreateWebauthnChallenges < ActiveRecord::Migration[8.1]
  def change
    create_table :webauthn_challenges do |t|
      t.string :challenge, null: false
      t.string :purpose, null: false
      t.string :binding_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :created_at, null: false
    end
    add_index :webauthn_challenges, %i[binding_digest purpose]
    add_index :webauthn_challenges, :expires_at
  end
end
