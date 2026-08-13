import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    const symbols = ["$", "$", "$", "$", "💵", "$", "💸", "$", "💵", "$", "💸", "💰"]

    for (let index = 0; index < 240; index += 1) {
      const dollar = document.createElement("span")
      dollar.className = "dollar-drop"
      dollar.textContent = symbols[index % symbols.length]
      dollar.style.left = `${Math.random() * 100}%`
      dollar.style.animationDelay = `${Math.random() * 2.2}s`
      dollar.style.animationDuration = `${4.8 + Math.random() * 2.4}s`
      dollar.style.fontSize = `${1.1 + Math.random() * 2.4}rem`
      dollar.style.setProperty("--dollar-drift", `${-160 + Math.random() * 320}px`)
      this.element.appendChild(dollar)
    }

    this.timeout = window.setTimeout(() => this.element.remove(), 9500)
  }

  disconnect() {
    window.clearTimeout(this.timeout)
  }
}
