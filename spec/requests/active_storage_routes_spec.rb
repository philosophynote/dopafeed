RSpec.describe "Active Storage の既定の経路" do
  it "ログインせずに direct upload を頼んでも経路が無く、blob を作らない" do
    post "/rails/active_storage/direct_uploads", params: { blob: { filename: "x.wav", byte_size: 4, checksum: "AAAAAAAAAAAAAAAAAAAAAA==", content_type: "audio/wav" } }

    expect(response).to have_http_status(:not_found)
    expect(ActiveStorage::Blob.count).to eq(0)
  end

  it "Disk への書き込み・読み出しの経路も出さない" do
    expect(Rails.application.routes.url_helpers).not_to respond_to(:update_rails_disk_service_url)
    expect(Rails.application.routes.url_helpers).not_to respond_to(:rails_blob_url)
  end
end
