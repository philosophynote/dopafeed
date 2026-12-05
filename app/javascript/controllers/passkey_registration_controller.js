import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// options と応答の JSON 変換はブラウザに任せる（iOS Safari 18.4 から）。手書きの base64url 変換は持たない。
export default class extends Controller {
  static targets = ["password", "error", "submit"]
  static values = { optionsUrl: String, createUrl: String }

  connect() {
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
      const options = await this.post(this.optionsUrlValue, { password: this.passwordTarget.value })
      this.passwordTarget.value = ""
      const credential = await navigator.credentials.create({ publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(options) })
      const result = await this.post(this.createUrlValue, { credential: credential.toJSON() })
      Turbo.visit(result.location, { action: "replace" })
    } catch (error) {
      this.showError(this.messageFor(error))
      this.submitTarget.disabled = false
    }
  }

  async post(url, body) {
    const response = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content },
      body: JSON.stringify(body)
    })
    // ログインが切れていると、ログイン画面へ転送された HTML が 200 で返る
    if (response.redirected) throw new Error("ログインが切れました。ログインし直してください")
    const json = await response.json().catch(() => ({}))
    if (!response.ok) throw new Error(json.error || "うまくいきませんでした。もう一度試してください")
    return json
  }

  messageFor(error) {
    if (error.name === "NotAllowedError") return "取りやめました。もう一度パスワードから"
    if (error.name === "InvalidStateError") return "この端末のパスキーはもうあります"
    return error.message
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.hidden = !message
    this.errorTarget.classList.toggle("hidden", !message)
  }
}
