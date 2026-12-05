import { Controller } from "@hotwired/stimulus"
import { swipeRows } from "controllers/swipe_rows"

// 複数の欄を残すと一覧が狭くなり、どの要約を読んでいたか見失う。
export default class extends Controller {
  collapseOthers(event) {
    swipeRows(this).forEach((row) => {
      if (row.element !== event.target) row.collapse()
    })
  }
}
