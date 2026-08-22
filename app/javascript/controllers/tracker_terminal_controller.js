import { Controller } from "@hotwired/stimulus"

// Purely cosmetic: Deliverabl's real pipeline builds one milestone in a single
// pass, but a terminal that instantly showed "done" would look dead on a big
// screen. This replays the milestone's real item names one at a time with a
// short delay so the tracker reads as alive and working, then loops.
export default class extends Controller {
  static values = { items: Array }
  static targets = ["output"]

  connect() {
    this.lines = []
    this.index = 0
    this.step()
  }

  disconnect() {
    window.clearTimeout(this.timer)
  }

  step() {
    const items = this.itemsValue.length > 0 ? this.itemsValue : [ "Analyzing requirements", "Planning implementation" ]
    const name = items[this.index % items.length]

    this.lines.push(`> ${name}`)
    this.render()

    this.timer = window.setTimeout(() => {
      this.lines[this.lines.length - 1] = `✓ ${name}`
      this.render()
      this.index += 1
      this.timer = window.setTimeout(() => this.step(), 400 + Math.random() * 900)
    }, this.workDuration(name))
  }

  // Not a real progress signal — Deliverabl actually builds a whole milestone
  // in one pass. This just varies the fake per-item delay so a short item
  // ("Add a footer link") resolves quickly and a longer, more involved-sounding
  // one ("Build the multi-step checkout flow with saved payment methods")
  // visibly takes longer, so the log doesn't tick at a robotic, uniform pace.
  workDuration(name) {
    const words = name.trim().split(/\s+/).length
    const base = 900 + words * 260
    const jitter = base * (0.7 + Math.random() * 0.6)
    return Math.min(jitter, 6500)
  }

  render() {
    this.outputTarget.textContent = this.lines.slice(-6).join("\n")
  }
}
