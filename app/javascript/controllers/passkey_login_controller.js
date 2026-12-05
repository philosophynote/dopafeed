import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

// 候補（conditional）とボタンは同じ challenge を使う。サーバーは出し直すと前の challenge を捨てるので、
// ボタンを押すたびに options を取り直すと、待っている候補の側が必ず通らなくなる。
export default class extends Controller {
  static targets = ["button", "field", "error"]
  static values = { optionsUrl: String, createUrl: String, refreshAfterMs: Number }

  connect() {
    if (!window.PublicKeyCredential?.parseRequestOptionsFromJSON) {
      this.element.hidden = true
      return
    }
    this.refreshIfStale = this.refreshIfStale.bind(this)
    document.addEventListener("visibilitychange", this.refreshIfStale)
    this.refresh()
  }

  disconnect() {
    document.removeEventListener("visibilitychange", this.refreshIfStale)
    this.pending?.abort()
  }

  // ホーム画面アプリを後ろに回して戻ると、待っている候補の challenge はサーバーで切れている。候補ごと張り直す
  refreshIfStale() {
    if (document.visibilityState !== "visible" || !this.stale()) return
    this.pending?.abort()
    this.refresh()
  }

  stale() {
    return !this.preparedAt || Date.now() - this.preparedAt > this.refreshAfterMsValue
  }

  // 取れなかったときの知らせはボタンを押したときに出す（開いただけで赤い文字を出さない）
  refresh({ conditional = true } = {}) {
    this.prepared = this.prepare(conditional)
    this.prepared.catch(() => {})
  }

  async prepare(conditional) {
    this.options = await this.post(this.optionsUrlValue, {})
    this.preparedAt = Date.now()
    if (conditional && await PublicKeyCredential.isConditionalMediationAvailable?.()) this.listen("conditional")
  }

  async start() {
    this.buttonTarget.disabled = true
    this.showError("")
    try {
      await this.ensurePrepared()
      await this.listen("optional")
    } catch (error) {
      this.showError(error.message)
    } finally {
      this.buttonTarget.disabled = false
    }
  }

  // 開いたときの取得に落ちていたら（回線・上限）、または開いてから時間がたっていたら、押したときに取り直す。
  // 落ちた約束や切れた challenge を使い続けると、読み直すまで入れない
  async ensurePrepared() {
    try {
      await this.prepared
      if (!this.stale()) return
    } catch {}
    this.pending?.abort()
    this.refresh({ conditional: false })
    await this.prepared
  }

  async listen(mediation) {
    this.pending?.abort()
    const pending = new AbortController()
    this.pending = pending
    try {
      const credential = await navigator.credentials.get({
        publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(this.options), mediation, signal: pending.signal
      })
      const result = await this.post(this.createUrlValue, { credential: credential.toJSON() })
      Turbo.visit(result.location, { action: "replace" })
    } catch (error) {
      if (pending.signal.aborted) return
      this.showError(this.messageFor(error))
      // 送った challenge はサーバーで使い切られている。取りやめた場合も、次の候補とボタンのために取り直す。
      // 候補が失敗したときに候補を張り直すと、すぐ失敗する環境で options を取り続けるので、ボタン用だけ取る
      this.refresh({ conditional: mediation !== "conditional" })
    }
  }

  async post(url, body) {
    const response = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content },
      body: JSON.stringify(body)
    }).catch(() => { throw new Error("通信できませんでした。もう一度試してください") })
    const json = await response.json().catch(() => ({}))
    if (!response.ok) throw new Error(json.error || "うまくいきませんでした。もう一度試してください")
    return json
  }

  messageFor(error) {
    if (error.name === "NotAllowedError") return "取りやめました"
    return error.message
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.classList.toggle("hidden", !message)
  }
}
