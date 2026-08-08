import { Controller } from "@hotwired/stimulus"

// Keeps an in-place Turbo workspace update feeling like an app update instead of a page visit.
export default class extends Controller {
  connect() {
    this.restore()
    this.beforeRender = this.remember.bind(this)
    document.addEventListener("turbo:before-frame-render", this.beforeRender)
  }

  disconnect() {
    document.removeEventListener("turbo:before-frame-render", this.beforeRender)
  }

  remember(event) {
    if (event.target !== this.element) return

    sessionStorage.setItem(this.key, JSON.stringify({
      scrollY: window.scrollY,
      openMilestones: [...this.element.querySelectorAll("[data-workspace-milestone][open]")].map((element) => element.dataset.workspaceMilestone)
    }))
  }

  restore() {
    const state = sessionStorage.getItem(this.key)
    if (!state) return

    sessionStorage.removeItem(this.key)
    const { scrollY, openMilestones } = JSON.parse(state)
    openMilestones.forEach((id) => this.element.querySelector(`[data-workspace-milestone="${id}"]`)?.setAttribute("open", ""))
    requestAnimationFrame(() => window.scrollTo({ top: scrollY, behavior: "instant" }))
  }

  get key() { return `project-workspace-${this.element.dataset.projectId}` }
}
