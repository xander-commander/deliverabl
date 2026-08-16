import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["section"]

  connect() {
    this.update()
  }

  update() {
    const selected = this.element.querySelector("input[type='radio']:checked")?.value

    this.sectionTargets.forEach((section) => {
      const visible = section.dataset.buildMethod === selected
      section.hidden = !visible
      section.querySelectorAll("input, textarea, select").forEach((input) => {
        input.disabled = !visible
      })
    })
  }
}
