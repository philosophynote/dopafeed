FactoryBot.define do
  factory :passkey do
    user
    sequence(:external_id) { |n| "credential-#{n}" }
    public_key { "public-key" }
    name { "iPhone" }
  end
end
