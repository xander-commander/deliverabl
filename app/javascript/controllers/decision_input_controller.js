import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["option", "custom", "customInput"]

  selectOption() {
    if (this.hasCustomInputTarget) this.customInputTarget.disabled = true
  }

  selectCustom() {
    this.customInputTarget.disabled = false
    this.customInputTarget.focus()
  }

  typeCustom() {
    this.customTarget.checked = true
    this.customInputTarget.disabled = false
  }
}
