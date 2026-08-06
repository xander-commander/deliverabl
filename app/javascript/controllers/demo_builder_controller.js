import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["milestones", "milestoneTemplate", "itemTemplate"]

  connect() {
    const indexes = Array.from(this.milestonesTarget.querySelectorAll("[data-demo-milestone-index]"))
      .map((element) => Number(element.dataset.demoMilestoneIndex))
      .filter(Number.isFinite)
    this.nextMilestoneIndex = indexes.length ? Math.max(...indexes) + 1 : 0
  }

  addMilestone() {
    if (this.milestonesTarget.querySelectorAll("[data-demo-milestone]").length >= 8) return

    const index = this.nextMilestoneIndex++
    const html = this.milestoneTemplateTarget.innerHTML.replaceAll("NEW_MILESTONE", index)
    this.milestonesTarget.insertAdjacentHTML("beforeend", html)
  }

  addItem(event) {
    const milestone = event.currentTarget.closest("[data-demo-milestone]")
    const items = milestone.querySelector("[data-demo-items]")
    if (items.querySelectorAll("[data-demo-item]").length >= 8) return

    const milestoneIndex = milestone.dataset.demoMilestoneIndex
    const itemIndex = Date.now().toString()
    const html = this.itemTemplateTarget.innerHTML
      .replaceAll("NEW_MILESTONE", milestoneIndex)
      .replaceAll("NEW_ITEM", itemIndex)
    items.insertAdjacentHTML("beforeend", html)
  }
}
