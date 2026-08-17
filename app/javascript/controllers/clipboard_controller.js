import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["source", "button", "status"]

  async copy() {
    try {
      await navigator.clipboard.writeText(this.sourceTarget.value)
    } catch (_) {
      this.sourceTarget.select()
      document.execCommand("copy")
      this.sourceTarget.setSelectionRange(0, 0)
    }

    this.buttonTarget.textContent = "Copied"
    this.statusTarget.hidden = false
  }
}
