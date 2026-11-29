import { Controller } from "@hotwired/stimulus"
import { playSpeech } from "controllers/sfx"

// 声は押したときに作る（月の回数を聴くコメントにだけ使う）。出来上がりは取得の応答で待つ。
// Turbo Stream の購読は欄が書いている途中の間しか張っていないので使わない。
// 押した時点で AudioContext は起きているので、待った後に鳴らしても iOS は止めない（ADR 0038）
export default class extends Controller {
  static targets = ["button", "label", "status"]
  static values = { url: String, interval: Number, credit: String, state: String }

  disconnect() {
    this.stop()
    clearTimeout(this.timer)
    this.gone = true
  }

  toggle() {
    if (this.playback) return this.stop()
    if (this.busy) return

    this.busy = true
    this.request().finally(() => { this.busy = false })
  }

  async request() {
    if (this.stateValue !== "ready") {
      const response = await this.send("POST")
      if (!response) return this.show("failed")
      const { state } = await response.json()
      if (state !== "ready") {
        this.show(state)
        if (state !== "generating") return
      }
    }
    const audio = await this.waitForAudio()
    if (audio) await this.play(audio)
  }

  async waitForAudio() {
    while (!this.gone) {
      const response = await this.send("GET")
      if (!response) return this.show("failed")
      if (response.status === 200 && response.headers.get("Content-Type")?.startsWith("audio/")) {
        this.stateValue = "ready"
        return response.arrayBuffer()
      }
      const { state } = await response.json().catch(() => ({ state: "failed" }))
      if (state !== "generating") return this.show(state)
      await new Promise((resolve) => { this.timer = setTimeout(resolve, this.intervalValue) })
    }
  }

  async play(audio) {
    try {
      this.playback = await playSpeech(audio)
    } catch {
      return this.show("failed")
    }
    this.show("playing")
    const current = this.playback
    current.ended.then(() => {
      if (this.playback === current) this.finish()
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
    try {
      return await fetch(this.urlValue, {
        method,
        headers: { Accept: "application/json, audio/wav", "X-CSRF-Token": token },
        credentials: "same-origin"
      })
    } catch {
      return null
    }
  }

  show(state) {
    const view = {
      ready: { label: "読み上げる", status: null },
      none: { label: "読み上げる", status: null },
      generating: { label: "声を作っています…", status: "声を作っています…", disabled: true },
      playing: { label: "止める", status: `再生中 · ${this.creditValue}` },
      failed: { label: "声を作り直す", status: "声を作れませんでした" },
      exhausted: { label: "今月はもう読み上げられません", status: "今月はもう読み上げられません", disabled: true }
    }[state] || { label: "声を作り直す", status: "声を作れませんでした" }

    if (state !== "playing") this.stateValue = state
    this.labelTarget.textContent = view.label
    this.buttonTarget.disabled = Boolean(view.disabled)
    this.statusTarget.textContent = view.status || ""
    this.statusTarget.hidden = !view.status
  }
}
