import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["all", "note", "button"]

  connect() {
    this.update()
  }

  toggleAll() {
    this.noteTargets.forEach((checkbox) => {
      checkbox.checked = this.allTarget.checked
    })
    this.update()
  }

  update() {
    if (!this.hasButtonTarget) return

    const selectedCount = this.noteTargets.filter((checkbox) => checkbox.checked).length
    const allSelected = selectedCount === this.noteTargets.length

    if (this.hasAllTarget) {
      this.allTarget.checked = allSelected
      this.allTarget.indeterminate = selectedCount > 0 && !allSelected
    }
    this.buttonTarget.disabled = selectedCount === 0
    this.buttonTarget.value = selectedCount === 0
      ? "Select notes to create milestones"
      : `Create milestones from ${selectedCount} ${selectedCount === 1 ? "note" : "notes"}`
  }
}
