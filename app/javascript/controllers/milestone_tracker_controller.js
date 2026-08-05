import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["tab", "panel", "cue"]
  static values = { index: Number }

  connect() {
    this.show(this.indexValue)
  }

  select(event) {
    this.show(Number(event.currentTarget.dataset.index))
  }

  show(index) {
    this.panelTargets.forEach((panel) => panel.hidden = Number(panel.dataset.index) !== index)
    this.tabTargets.forEach((tab) => {
      const selected = Number(tab.dataset.index) === index
      tab.setAttribute("aria-selected", selected.toString())
      tab.classList.toggle("ring-4", selected)
      tab.classList.toggle("ring-orange-200", selected)
      tab.classList.toggle("-translate-y-1", selected)
      tab.classList.toggle("shadow-xl", selected)
      const cue = tab.querySelector("[data-milestone-tracker-target='cue']")
      if (cue) cue.textContent = selected ? "Viewing details ↓" : "View details ↓"
    })
  }
}
