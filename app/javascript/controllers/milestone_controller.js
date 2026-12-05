import { Controller } from "@hotwired/stimulus"
import { play } from "controllers/sfx"

const SWIPED = /\/articles\/(\d+)\/(dismissal|bookmark)$/

// 数は記事の id の集まりで持つ。払いは離した瞬間に、流しはサーバーが消したと返した本数を、同じ集まりに入れる。
// サーバーには残さない。読了の「n 連続」やストリークに混ぜると、消すだけで読書の報酬が増える（ADR 0023）
export default class extends Controller {
  static targets = ["cheer", "burst"]
  static values = { smallEvery: Number, largeEvery: Number }

  connect() {
    this.reset()
  }

  // 写しと bfcache から戻ったら 0 から。初めて読み込んだときの pageshow は load の後に来るので、それまでの数を消さない
  reset(event) {
    if (event?.type === "pageshow" && !event.persisted) return

    this.counted = new Set()
    this.late = new Set()
    this.saved = new Set()
    this.best = 0
    this.clear()
  }

  // 処理モードの払いはコンボの帯が数える。両方で鳴らすと 1 本に節目の音が 2 つ重なる
  swiped({ detail: { form } }) {
    if (this.element.hasAttribute("data-process-mode")) return

    const [id, kind] = this.parse(form)
    if (!id) return

    this.late.delete(id)
    this.add([id], kind === "bookmark" ? id : null)
  }

  // 待ちの上限を越えた送信は止めずに列だけ進めるので、失敗に見えた払いの成功が後から届くことがある。そのときは数え直す
  swipeFailed({ detail: { form } }) {
    const [id] = this.parse(form)
    if (this.counted.delete(id)) this.late.add(id)
  }

  flowed({ detail: { ids } }) {
    this.add(ids)
  }

  // 「元に戻す」と薄い行の「戻す」は列で飛ばされることがあるので応答で引く。数えていない記事（片付けた分）を戻しても何も引かない。
  // 後から届いた払いの成功は数え直すが、押していない瞬間に鳴らさないよう演出は出さない
  submitted({ target: form, detail: { success } }) {
    if (!success || !(form instanceof HTMLFormElement)) return

    const [id] = this.parse(form)
    if (form.querySelector("input[name='_method']")?.value === "delete") {
      const ids = id ? [id] : [...form.querySelectorAll("input[name='article_ids[]']")].map((input) => input.value)
      ids.forEach((undone) => this.counted.delete(undone))
    } else if (id && this.late.delete(id)) {
      this.counted.add(id)
      this.best = Math.max(this.best, this.counted.size)
    }
  }

  // 一度に出すのは一番大きい 1 つ（ADR 0022）。節目は回の最高到達を越えたときだけ。戻して払い直すだけで報酬が出ないようにする。
  // 保存は記事ごとに一度。まとめて届いた流しは、越えた節目を 1 回だけ出す
  add(ids, savedId = null) {
    const before = Math.max(this.best, this.counted.size)
    ids.forEach((id) => this.counted.add(id))
    const count = this.counted.size
    this.best = Math.max(before, count)
    const fantastic = savedId !== null && !this.saved.has(savedId)
    if (savedId !== null) this.saved.add(savedId)

    if (this.crossed(this.largeEveryValue, before, count)) return this.cheer("great", "Great!", "combo_great", { burst: true })
    if (fantastic) return this.cheer("fantastic", "Fantastic!", "fantastic", { burst: true })
    if (this.crossed(this.smallEveryValue, before, count)) return this.cheer("good", "Good!", "combo_nice")
    this.clear()
  }

  crossed(every, before, count) {
    return every > 0 && Math.floor(count / every) > Math.floor(before / every)
  }

  cheer(tier, text, cue, { burst = false } = {}) {
    this.clear()
    this.cheerTarget.textContent = text
    this.restartAnimation(this.cheerTarget, `is-${tier}`)
    if (burst && !matchMedia("(prefers-reduced-motion: reduce)").matches) this.restartAnimation(this.burstTarget, "is-bursting")
    play(cue)
  }

  // 文字は aria-live の中にあるので、消えた後も残すと次に何か入ったときにまた読み上げられる
  finished(event) {
    if (event.target === this.cheerTarget) this.clear()
  }

  clear() {
    if (!this.hasCheerTarget) return

    this.cheerTarget.textContent = ""
    this.cheerTarget.classList.remove("is-good", "is-great", "is-fantastic")
    this.burstTarget.classList.remove("is-bursting")
  }

  restartAnimation(element, className) {
    element.classList.remove(className)
    void element.offsetWidth
    element.classList.add(className)
  }

  parse(form) {
    const match = new URL(form.action).pathname.match(SWIPED)
    return match ? [match[1], match[2]] : []
  }
}
