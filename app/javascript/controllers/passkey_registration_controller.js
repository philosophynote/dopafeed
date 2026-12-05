import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { confirmWithPasskey, sendJSON } from "controllers/passkey_requests"

// options と応答の JSON 変換はブラウザに任せる（iOS Safari 18.4 から）。手書きの base64url 変換は持たない。
// 鍵で確かめるときは、確かめると作るを別々のタップにする。Safari の WebAuthn はタップごとの操作を要し、
// 1 回のタップで確かめてから続けて作らせると、作る側が操作の外とみなされて NotAllowedError で落ちうる。
export default class extends Controller {
  static targets = ["password", "error", "submit"]
  static values = { optionsUrl: String, createUrl: String, reauthenticationUrl: String, createLabel: String }

  connect() {
    // Turbo のキャッシュには押した後のラベルのまま写るので、最初のラベルは要素に残して読み戻す
    this.submitTarget.dataset.initialLabel ||= this.submitTarget.value
    this.initialLabel = this.submitTarget.dataset.initialLabel
    this.submitTarget.value = this.initialLabel
    this.submitTarget.disabled = false
    this.showError("")
    if (!window.PublicKeyCredential?.parseCreationOptionsFromJSON) {
      this.showError("このブラウザはパスキーに対応していません")
      this.submitTarget.disabled = true
    }
  }

  async register(event) {
    event.preventDefault()
    this.submitTarget.disabled = true
    this.showError("")
    try {
      if (!this.options) {
        this.options = await sendJSON(this.optionsUrlValue, await this.proof())
        if (!this.hasPasswordTarget) return this.askToCreate()
      }
      const credential = await navigator.credentials.create({ publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(this.options) })
      const result = await sendJSON(this.createUrlValue, { credential: credential.toJSON() })
      Turbo.visit(result.location, { action: "replace" })
    } catch (error) {
      this.options = null
      this.submitTarget.value = this.initialLabel
      this.showError(this.messageFor(error))
    } finally {
      this.submitTarget.disabled = false
    }
  }

  async proof() {
    if (!this.hasPasswordTarget) return { credential: await confirmWithPasskey(this.reauthenticationUrlValue) }

    const password = this.passwordTarget.value
    this.passwordTarget.value = ""
    return { password }
  }

  askToCreate() {
    this.submitTarget.value = this.createLabelValue
  }

  messageFor(error) {
    if (error.name === "NotAllowedError") return this.hasPasswordTarget ? "取りやめました。もう一度パスワードから" : "取りやめました。もう一度はじめから"
    if (error.name === "InvalidStateError") return "この端末のパスキーはもうあります"
    return error.message
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.hidden = !message
    this.errorTarget.classList.toggle("hidden", !message)
  }
}
