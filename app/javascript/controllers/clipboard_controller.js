import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["source", "button"]
  static values = { shareUrl: String }

  async copy() {
    await navigator.clipboard.writeText(this.sourceTarget.value)
    await this.markShared()
    const original = this.buttonTarget.textContent
    this.buttonTarget.textContent = "Copied!"
    window.setTimeout(() => { this.buttonTarget.textContent = original }, 2000)
  }

  async markShared() {
    if (!this.hasShareUrlValue) return

    const token = document.querySelector("meta[name='csrf-token']")?.content
    await fetch(this.shareUrlValue, {
      method: "POST",
      headers: { "X-CSRF-Token": token, "Accept": "application/json" }
    })
  }
}
