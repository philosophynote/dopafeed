import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"
import { playSpeech } from "controllers/sfx"

// 出来上がりは取得の応答で待つ。Turbo Stream の購読は欄が書いている途中の間しか張っていないので使わない（ADR 0038）
export default class extends Controller {
  static targets = ["button", "label", "status"]
  static values = { url: String, interval: Number, credit: String, state: String }

  connect() {
    this.gone = false
    this.busy = false
    this.aborter = new AbortController()
    // 控えに残す画面を再生中のまま撮らせない。戻ったときに鳴っていないのに「止める」が出る
    this.beforeCache = () => this.stop()
    document.addEventListener("turbo:before-cache", this.beforeCache)
    // 読み直し・戻るで作っている途中のカードが出たら、待ちを引き継ぐ。押した操作ではないので鳴らさない
    if (this.stateValue === "generating") this.run(() => this.waitForAudio())
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.beforeCache)
    this.gone = true
    this.aborter.abort()
    clearTimeout(this.timer)
    this.stop()
  }

  toggle() {
    if (this.playback) return this.stop()
    this.run(() => this.request())
  }

  run(work) {
    if (this.busy) return
    this.busy = true
    work().finally(() => { this.busy = false })
  }

  async request() {
    if (this.stateValue !== "ready") {
      const response = await this.send("POST")
      if (this.gone) return
      if (!response) return this.show("failed")
      const { state } = await response.json().catch(() => ({ state: "failed" }))
      if (this.gone) return
      if (state !== "ready") {
        this.show(state)
        if (state !== "generating") return
      }
    }
    const audio = this.audio || await this.waitForAudio()
    if (audio && !this.gone) await this.play(audio)
  }

  async waitForAudio() {
    while (!this.gone) {
      const response = await this.send("GET")
      if (this.gone) return
      if (!response) return this.show("failed")
      if (response.status === 200 && response.headers.get("Content-Type")?.startsWith("audio/")) {
        const audio = await response.arrayBuffer().catch(() => null)
        if (this.gone) return
        if (!audio) return this.show("failed")
        this.audio = audio
        this.show("ready")
        return audio
      }
      const { state } = await response.json().catch(() => ({ state: "failed" }))
      if (this.gone) return
      if (state !== "generating") return this.show(state)
      this.show("generating")
      await new Promise((resolve) => { this.timer = setTimeout(resolve, this.intervalValue) })
    }
  }

  async play(audio) {
    let playback
    try {
      // decodeAudioData は渡した ArrayBuffer を手放すので、2 回目に鳴らす分を残して写しを渡す
      playback = await playSpeech(audio.slice(0))
    } catch {
      return this.show("failed")
    }
    if (this.gone) return playback.stop()

    this.playback = playback
    this.show("playing")
    playback.ended.then(() => {
      if (this.playback === playback) this.finish()
    })
  }

  stop() {
    if (!this.playback) return
    this.playback.stop()
    this.finish()
  }

  finish() {
    this.playback = null
    this.show("ready")
  }

  async send(method) {
    const token = document.querySelector("meta[name='csrf-token']")?.content
    let response
    try {
      response = await fetch(this.urlValue, {
        method,
        headers: { Accept: "application/json, audio/wav", "X-CSRF-Token": token },
        credentials: "same-origin",
        signal: this.aborter.signal
      })
    } catch {
      return null
    }
    // ログインが切れると、fetch はログイン画面への転送を追って 200 の HTML を受ける。失敗と出すより画面ごと移す
    if (response.redirected) {
      this.gone = true
      Turbo.visit(response.url)
      return null
    }
    return response
  }

  show(given) {
    const views = {
      ready: { label: "読み上げる", status: null },
      none: { label: "読み上げる", status: null },
      generating: { label: "声を作っています…", status: "声を作っています…", disabled: true },
      playing: { label: "止める", status: `再生中 · ${this.creditValue}` },
      failed: { label: "声を作り直す", status: "声を作れませんでした" },
      exhausted: { label: "今月はもう読み上げられません", status: "今月はもう読み上げられません", disabled: true }
    }
    const state = given in views ? given : "failed"
    const view = views[state]

    if (state !== "playing") this.stateValue = state
    this.labelTarget.textContent = view.label
    this.buttonTarget.disabled = Boolean(view.disabled)
    this.statusTarget.textContent = view.status || ""
    this.statusTarget.hidden = !view.status
  }
}
