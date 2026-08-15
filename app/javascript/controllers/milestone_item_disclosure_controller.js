import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "panel", "text", "cue", "icon"]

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
    this.iconTarget.classList.toggle("rotate-180", expanded)
  }
}
