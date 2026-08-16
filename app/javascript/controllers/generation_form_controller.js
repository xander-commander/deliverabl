import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "overlay"]

  disconnect() {
    document.body.classList.remove("overflow-hidden")
  }

  start(event) {
    const submitter = event.submitter
    if (!submitter || !this.buttonTargets.includes(submitter)) return

    if (this.submitting) {
      event.preventDefault()
      return
    }

    this.submitting = true
    this.buttonTargets.forEach((button) => {
      button.disabled = true
      button.setAttribute("aria-disabled", "true")
    })
    this.overlayTarget.hidden = false
    document.body.classList.add("overflow-hidden")
  }
}
