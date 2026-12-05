class User < ApplicationRecord
  # メールでのパスワードリセットは無い（本番に SMTP が無い。ADR 0005）。使わないリセット用トークンを生やさない
  has_secure_password reset_token: false
  has_many :sessions, dependent: :destroy
  has_many :passkeys, dependent: :destroy
  # WebAuthn の user handle は認証器に残るので、メールのような個人情報や連番を入れない。
  # ブラウザは base64url として読むので、長さが 4 の倍数でないと読み戻した userHandle が保存値と一致しない
  has_secure_token :webauthn_id, length: 36

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  # 鍵を消すとパスワードでの入口が開く。なくした端末に残るセッションや進行中の challenge が、開いた後まで生き残らないよう、
  # パスワードの入れ替えと一緒に 1 つのトランザクションで消す
  def recover_from_lost_passkeys!(password:)
    raise ArgumentError, "新しいパスワードが空です" if password.to_s.strip.empty?

    transaction do
      passkeys.destroy_all
      WebauthnChallenge.delete_all
      sessions.destroy_all
      update!(password: password)
    end
  end
end
