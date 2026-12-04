import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { confirmWithPasskey, sendJSON } from "controllers/passkey_requests"

export default class extends Controller {
  static targets = ["button", "error"]
  static values = { url: String, reauthenticationUrl: String }

  connect() {
    if (!window.PublicKeyCredential?.parseRequestOptionsFromJSON) {
      this.showError("このブラウザはパスキーに対応していません")
      this.buttonTarget.disabled = true
    }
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
