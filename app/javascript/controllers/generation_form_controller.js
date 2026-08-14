import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "overlay", "progress", "progressTrack"]

  disconnect() {
    if (this.animationFrame) cancelAnimationFrame(this.animationFrame)
  }

  start() {
    this.buttonTarget.disabled = true
    this.buttonTarget.setAttribute("aria-disabled", "true")
    this.overlayTarget.hidden = false
    document.body.classList.add("overflow-hidden")
    this.startedAt = performance.now()
    this.animateProgress(this.startedAt)
  }

  animateProgress(now) {
    const elapsed = now - this.startedAt
    const progress = 8 + 84 * (1 - Math.exp(-elapsed / 18000))

    this.progressTarget.style.width = `${progress}%`
    this.progressTrackTarget.setAttribute("aria-valuenow", Math.round(progress))
    this.animationFrame = requestAnimationFrame((nextFrame) => this.animateProgress(nextFrame))
  }
}
