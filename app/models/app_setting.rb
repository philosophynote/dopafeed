class AppSetting < ApplicationRecord
  # 使う人は一人なので行も一つ。id を固定し、同時に作られても主キーの一意で 2 行目を弾く
  SINGLETON_ID = 1

  def self.current
    find_by(id: SINGLETON_ID) || new(id: SINGLETON_ID)
  end

  def self.judgments_enabled?
    current.judgments_enabled
  end

  def self.write!(**attributes)
    current.update!(attributes)
  rescue ActiveRecord::RecordNotUnique
    retry
  end
end
