export async function sendJSON(url, body, method = "POST") {
  const response = await fetch(url, {
    method,
    headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": document.querySelector("meta[name=csrf-token]")?.content },
    body: JSON.stringify(body)
  })
  // ログインが切れていると、ログイン画面へ転送された HTML が 200 で返る
  if (response.redirected) throw new Error("ログインが切れました。ログインし直してください")
  const json = await response.json().catch(() => ({}))
  if (!response.ok) throw new Error(json.error || "うまくいきませんでした。もう一度試してください")
  return json
}

export async function confirmWithPasskey(optionsUrl) {
  const options = await sendJSON(optionsUrl, {})
  const credential = await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(options) })
  return credential.toJSON()
}
