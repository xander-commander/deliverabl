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
    }, this.workDuration())
  }

  // Not a real progress signal — Deliverabl actually builds a whole milestone
  // in one pass. ~10 minutes is a reasonable average for one real coding item,
  // so the fake log paces itself there (with light jitter) instead of finishing
  // in seconds. If the milestone genuinely completes before the log gets
  // through every item, the tracker just stops rendering this panel on the
  // next poll and the step itself shows fully checked off — see _tracker.html.erb.
  workDuration() {
    const minutes = 9 + Math.random() * 2
    return minutes * 60 * 1000
  }

  render() {
    this.outputTarget.textContent = this.lines.slice(-6).join("\n")
  }
}
