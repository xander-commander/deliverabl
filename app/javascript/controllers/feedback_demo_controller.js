import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["thread", "type", "message"]

  submit(event) {
    event.preventDefault()

    const message = this.messageTarget.value.trim()
    if (!message) {
      this.messageTarget.focus()
      return
    }

    const article = document.createElement("article")
    article.className = "rounded-xl border border-stone-700 bg-stone-900 px-4 py-3"

    const meta = document.createElement("div")
    meta.className = "flex justify-between gap-4 text-xs text-stone-400"

    const author = document.createElement("span")
    author.textContent = "You · Client"

    const type = document.createElement("span")
    type.className = "font-medium text-orange-300"
    type.textContent = this.typeTarget.value

    const body = document.createElement("p")
    body.className = "mt-2 text-sm text-stone-100"
    body.textContent = message

    meta.append(author, type)
    article.append(meta, body)
    this.threadTarget.append(article)

    this.messageTarget.value = ""
    this.messageTarget.focus()
  }
}
