import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["all", "note", "button"]

  connect() {
    if (this.element.matches("details[data-testid='milestone-planning-disclosure']")) {
      this.element.open = false
    }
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

    const selected = this.noteTargets.filter((checkbox) => checkbox.checked)
    const selectedCount = selected.length
    const allSelected = selectedCount === this.noteTargets.length

    if (this.hasAllTarget) {
      this.allTarget.checked = allSelected
      this.allTarget.indeterminate = selectedCount > 0 && !allSelected
    }
    this.buttonTarget.disabled = selectedCount === 0
    const sourceKinds = [...new Set(selected.map((checkbox) => checkbox.dataset.sourceKind))]
    const sourceLabel = sourceKinds.length === 1 ? sourceKinds[0] : "source"
    this.buttonTarget.value = selectedCount === 0
      ? "Select notes, documents, or images"
      : `Create milestones from ${selectedCount} ${sourceLabel}${selectedCount === 1 ? "" : "s"}`
  }
}
