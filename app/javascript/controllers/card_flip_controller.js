import { Controller } from "@hotwired/stimulus"

// 見えない面は inert で読み上げとフォーカスから外す。backface-visibility は見た目を隠すだけで、裏の文字も読まれてしまう
export default class extends Controller {
  static targets = ["button", "front", "back"]

  toggle() {
    this.show(!this.element.classList.contains("is-flipped"))
  }

  // 裏のままキャッシュに入ると、履歴で戻ったときに裏から始まる
  reset() {
    this.show(false)
  }

  show(flipped) {
    this.element.classList.toggle("is-flipped", flipped)
    this.buttonTarget.setAttribute("aria-pressed", String(flipped))
    this.frontTarget.inert = flipped
    this.backTarget.inert = !flipped
  }
}
