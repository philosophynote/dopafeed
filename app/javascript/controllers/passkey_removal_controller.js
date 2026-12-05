import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { confirmWithPasskey, sendJSON } from "controllers/passkey_requests"

export default class extends Controller {
  static targets = ["button", "error"]
  static values = { url: String, reauthenticationUrl: String }

  // Turbo のキャッシュには押した後の無効なボタンのまま写るので、つなぐたびに状態を戻す
  connect() {
    const supported = Boolean(window.PublicKeyCredential?.parseRequestOptionsFromJSON)
    this.buttonTarget.disabled = !supported
    this.showError(supported ? "" : "このブラウザはパスキーに対応していません")
  }

  async remove() {
    this.buttonTarget.disabled = true
    this.showError("")
    try {
      const credential = await confirmWithPasskey(this.reauthenticationUrlValue)
      const result = await sendJSON(this.urlValue, { credential }, "DELETE")
      Turbo.visit(result.location, { action: "replace" })
    } catch (error) {
      this.showError(error.name === "NotAllowedError" ? "取りやめました" : error.message)
      this.buttonTarget.disabled = false
    }
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.classList.toggle("hidden", !message)
  }
}
