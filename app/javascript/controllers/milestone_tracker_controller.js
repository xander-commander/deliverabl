import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["tab", "panel", "cue"]
  static values = { index: Number }

  connect() {
    this.placeVerticalPanels()
    this.show(this.indexValue)
  }

  select(event) {
    const tab = event.currentTarget
    this.show(Number(tab.dataset.index))
    this.scrollToVerticalTab(tab)
  }

  show(index) {
    this.panelTargets.forEach((panel) => panel.hidden = Number(panel.dataset.index) !== index)
    this.tabTargets.forEach((tab) => {
      const selected = Number(tab.dataset.index) === index
      tab.setAttribute("aria-selected", selected.toString())
      if (!tab.classList.contains("milestone-color-tab")) {
        tab.classList.toggle("ring-4", selected)
        tab.classList.toggle("ring-orange-200", selected)
        tab.classList.toggle("-translate-y-1", selected)
        tab.classList.toggle("shadow-xl", selected)
      }
      const cue = tab.querySelector("[data-milestone-tracker-target='cue']")
      const arrow = "↓"
      if (cue) cue.textContent = `${selected ? "Viewing details" : "View details"} ${arrow}`
    })
  }

  placeVerticalPanels() {
    this.tabTargets.forEach((tab) => {
      if (tab.dataset.orientation !== "vertical") return

      const panel = this.panelTargets.find((candidate) => candidate.dataset.index === tab.dataset.index)
      if (panel) tab.insertAdjacentElement("afterend", panel)
    })
  }

  scrollToVerticalTab(tab) {
    if (tab.dataset.orientation !== "vertical") return

    requestAnimationFrame(() => {
      const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches
      tab.scrollIntoView({ behavior: reducedMotion ? "auto" : "smooth", block: "start" })
    })
  }
}
