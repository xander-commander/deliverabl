import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { percentage: Number }
  static targets = ["fill"]

  connect() {
    this.fillTarget.style.width = "0%"
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        this.fillTarget.style.width = `${this.percentageValue}%`
      })
    })
  }
}
