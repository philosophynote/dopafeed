// outlet にすると Stimulus は行がつながるたびに文書全体を探し直し、未読が多いと一覧の描き替えが行数の二乗で重くなる。使う時にだけ探す
export function swipeRows(controller) {
  return [...controller.element.querySelectorAll("[data-controller~='swipe']")]
    .map((element) => controller.application.getControllerForElementAndIdentifier(element, "swipe"))
    .filter(Boolean)
}
