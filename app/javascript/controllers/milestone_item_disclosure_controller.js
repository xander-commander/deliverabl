import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "panel", "text", "cue", "icon"]

  connect() {
    this.resizeObserver = new ResizeObserver(() => this.updateCueVisibility())
    this.resizeObserver.observe(this.textTarget)
    this.animationFrame = requestAnimationFrame(() => this.updateCueVisibility())
  }

  disconnect() {
    this.resizeObserver?.disconnect()
    cancelAnimationFrame(this.animationFrame)
  }

  toggle() {
    this.setExpanded(this.panelTarget.hidden)
  }

  toggleFromRow(event) {
    if (event.target.closest("button, a, input, select, textarea, summary, details, form")) return

    this.toggle()
  }

  setExpanded(expanded) {
    this.panelTarget.hidden = !expanded
    this.buttonTarget.setAttribute("aria-expanded", expanded.toString())
    this.textTarget.classList.toggle("truncate", !expanded)
    this.textTarget.classList.toggle("whitespace-normal", expanded)
    this.textTarget.classList.toggle("break-words", expanded)
    this.cueTarget.textContent = expanded ? "Hide details" : "View details"
    this.cueTarget.hidden = false
    this.iconTarget.classList.toggle("rotate-180", expanded)

    if (!expanded) this.updateCueVisibility()
  }

  updateCueVisibility() {
    if (this.buttonTarget.getAttribute("aria-expanded") === "true") return

    this.cueTarget.hidden = this.textTarget.scrollWidth <= this.textTarget.clientWidth + 1
  }
}
