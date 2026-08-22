import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { interval: { type: Number, default: 5000 } }

  connect() {
    this.timer = window.setInterval(() => this.element.reload(), this.intervalValue)
  }

  disconnect() {
    window.clearInterval(this.timer)
  }
}
