import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "overlay", "overlayTitle", "overlayMessage"]

  connect() {
    this.defaultOverlayTitle = this.hasOverlayTitleTarget ? this.overlayTitleTarget.textContent : ""
    this.defaultOverlayMessage = this.hasOverlayMessageTarget ? this.overlayMessageTarget.textContent : ""
    this.finish = this.finish.bind(this)
    window.addEventListener("pagehide", this.finish)
    window.addEventListener("pageshow", this.finish)
  }

  disconnect() {
    window.removeEventListener("pagehide", this.finish)
    window.removeEventListener("pageshow", this.finish)
    this.finish()
  }

  start(event) {
    const submitter = event.submitter
    if (!submitter || !this.buttonTargets.includes(submitter)) return

    if (this.submitting) {
      event.preventDefault()
      return
    }

    this.submitting = true
    if (this.hasOverlayTitleTarget) {
      this.overlayTitleTarget.textContent = submitter.dataset.generationFormTitle || this.defaultOverlayTitle
    }
    if (this.hasOverlayMessageTarget) {
      this.overlayMessageTarget.textContent = submitter.dataset.generationFormMessage || this.defaultOverlayMessage
    }
    this.buttonTargets.forEach((button) => {
      button.disabled = true
      button.setAttribute("aria-disabled", "true")
    })
    this.overlayTarget.hidden = false
    document.body.classList.add("overflow-hidden")

    window.addEventListener("submit", () => {
      if (event.defaultPrevented) this.finish()
    }, { once: true })
  }

  finish() {
    this.submitting = false
    this.buttonTargets.forEach((button) => {
      button.disabled = false
      button.removeAttribute("aria-disabled")
    })
    if (this.hasOverlayTarget) this.overlayTarget.hidden = true
    document.body.classList.remove("overflow-hidden")
  }
}
