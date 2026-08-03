import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { delay: { type: Number, default: 10000 } }

  connect() {
    this.timeout = window.setTimeout(() => this.dismiss(), this.delayValue)
  }

  disconnect() {
    window.clearTimeout(this.timeout)
  }

  dismiss() {
    this.element.classList.add("opacity-0", "-translate-y-2", "transition", "duration-300")
    window.setTimeout(() => this.element.remove(), 300)
  }
}
