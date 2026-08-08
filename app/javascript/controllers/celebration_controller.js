import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    const symbols = ["$", "$", "$", "💵"]

    for (let index = 0; index < 48; index += 1) {
      const dollar = document.createElement("span")
      dollar.className = "dollar-drop"
      dollar.textContent = symbols[index % symbols.length]
      dollar.style.left = `${Math.random() * 100}%`
      dollar.style.animationDelay = `${Math.random() * 1.2}s`
      dollar.style.animationDuration = `${2.8 + Math.random() * 2.2}s`
      dollar.style.fontSize = `${1.2 + Math.random() * 1.8}rem`
      dollar.style.setProperty("--dollar-drift", `${-90 + Math.random() * 180}px`)
      this.element.appendChild(dollar)
    }

    this.timeout = window.setTimeout(() => this.element.remove(), 6000)
  }

  disconnect() {
    window.clearTimeout(this.timeout)
  }
}
