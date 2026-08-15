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
    const wasSelected = tab.getAttribute("aria-selected") === "true"

    this.show(wasSelected ? -1 : Number(tab.dataset.index))
    if (!wasSelected) this.scrollToVerticalTab(tab)
  }

  show(index) {
    const hasSelection = this.tabTargets.some((tab) => Number(tab.dataset.index) === index)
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
      if (cue) {
        const label = selected ? "Hide details" : !hasSelection && tab.classList.contains("client-tracker-current") ? "Start here → View details" : "View details"
        cue.textContent = `${label} ${selected ? "↑" : "↓"}`
      }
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
