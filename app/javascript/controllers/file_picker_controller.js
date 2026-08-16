import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "filename", "submit"]
  static values = { submitLabel: String }

  update() {
    const file = this.inputTarget.files[0]

    this.filenameTarget.textContent = file ? file.name : "No file selected"
    this.submitTarget.disabled = !file
    if (file) {
      this.submitTarget.value = this.hasSubmitLabelValue ? this.submitLabelValue : (file.name.toLowerCase().endsWith(".csv") ? "Upload CSV" : "Upload PDF")
    }
  }
}
