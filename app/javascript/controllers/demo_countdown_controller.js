import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["time", "notice"]
  static values = { expiresAt: String, endedUrl: String }

  connect() {
    this.tick()
    this.timer = window.setInterval(() => this.tick(), 1000)
  }

  disconnect() { window.clearInterval(this.timer) }

  tick() {
    const remaining = new Date(this.expiresAtValue).getTime() - Date.now()
    if (remaining <= 0) { window.location.assign(this.endedUrlValue); return }
    const minutes = Math.floor(remaining / 60000)
    const seconds = Math.floor((remaining % 60000) / 1000)
    this.timeTarget.textContent = `${minutes}:${seconds.toString().padStart(2, "0")}`
    if (this.hasNoticeTarget) this.noticeTarget.hidden = remaining > 10 * 60 * 1000
  }
}
