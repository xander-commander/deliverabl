import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["summary", "preview", "show", "hide"]

  connect() {
    this.canExpand = true
    this.resizeObserver = new ResizeObserver(() => this.update())
    this.resizeObserver.observe(this.previewTarget)
    requestAnimationFrame(() => this.update())
  }

  disconnect() {
    this.resizeObserver?.disconnect()
  }

  preventUnneededToggle(event) {
    if (!this.canExpand) event.preventDefault()
  }

  update() {
    if (this.previewTarget.clientHeight === 0) return

    this.canExpand = this.previewTarget.scrollHeight > this.previewTarget.clientHeight + 1
    this.showTarget.hidden = !this.canExpand
    this.hideTarget.hidden = !this.canExpand
    this.summaryTarget.classList.toggle("cursor-pointer", this.canExpand)
    this.summaryTarget.classList.toggle("cursor-default", !this.canExpand)
    this.summaryTarget.tabIndex = this.canExpand ? 0 : -1
    this.summaryTarget.setAttribute("aria-disabled", String(!this.canExpand))

    if (!this.canExpand) this.element.open = false
  }
}
