import { Controller } from "@hotwired/stimulus"
import { swipeRows } from "controllers/swipe_rows"

// 複数の欄を残すと一覧が狭くなり、どの要約を読んでいたか見失う。
// 上の欄を畳むと押した行が欄の高さだけ上へ詰まる。ブラウザのスクロールアンカーには任せない: アンカーは畳む欄の中に付いていることが多く、
// 欄ごと隠れると位置を保たない（iPhone の Safari でも Chrome でも）。巻き戻すとアンカーは選び直されるので、ブラウザと二重には合わせない
export default class extends Controller {
  collapseOthers(event) {
    const before = event.target.getBoundingClientRect().top
    swipeRows(this).forEach((row) => {
      if (row.element !== event.target) row.collapse()
    })
    const shift = event.target.getBoundingClientRect().top - before
    if (shift !== 0) window.scrollBy({ top: shift, behavior: "instant" })
  }
}
