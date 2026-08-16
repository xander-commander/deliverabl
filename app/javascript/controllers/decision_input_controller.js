import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["option", "deferred"]

  selectOption() {
    this.deferredTarget.checked = false
  }

  selectDeferred() {
    this.optionTargets.forEach((option) => { option.checked = false })
  }
}
