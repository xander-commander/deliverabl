import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "icon", "label"]

  connect() {
    this.applyTheme(document.documentElement.dataset.theme || this.preferredTheme)
  }

  toggle() {
    const nextTheme = document.documentElement.dataset.theme === "dark" ? "light" : "dark"
    try { localStorage.setItem(this.storageKey, nextTheme) } catch (_) {}
    this.applyTheme(nextTheme)
  }

  applyTheme(theme) {
    document.documentElement.dataset.theme = theme
    const dark = theme === "dark"

    this.buttonTargets.forEach((button) => {
      button.setAttribute("aria-pressed", dark.toString())
      button.setAttribute("aria-label", dark ? "Switch to light mode" : "Switch to dark mode")
      button.title = dark ? "Switch to light mode" : "Switch to dark mode"
    })
    this.iconTargets.forEach((icon) => { icon.textContent = dark ? "☀" : "☾" })
    this.labelTargets.forEach((label) => { label.textContent = dark ? "Light" : "Dark" })
  }

  get preferredTheme() {
    let savedTheme
    try { savedTheme = localStorage.getItem(this.storageKey) } catch (_) {}
    if (savedTheme === "dark" || savedTheme === "light") return savedTheme

    return "light"
  }

  get storageKey() {
    return this.element.dataset.themeStorageKey || "workspace-theme"
  }
}
