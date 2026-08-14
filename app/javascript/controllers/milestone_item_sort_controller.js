import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["item", "status"]
  static values = { url: String }

  dragstart(event) {
    this.draggedItem = event.currentTarget.closest("[data-milestone-item-sort-target='item']")
    if (!this.draggedItem) return

    this.originalIds = this.itemTargets.map((item) => item.dataset.itemId)
    this.dropped = false
    this.draggedItem.classList.add("opacity-50")
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", this.draggedItem.dataset.itemId)
  }

  dragover(event) {
    if (!this.draggedItem) return

    event.preventDefault()
    event.dataTransfer.dropEffect = "move"
    const target = event.target.closest("[data-milestone-item-sort-target='item']")
    if (!target || target === this.draggedItem || !this.element.contains(target)) return

    const bounds = target.getBoundingClientRect()
    const insertAfter = event.clientY > bounds.top + bounds.height / 2
    target.parentNode.insertBefore(this.draggedItem, insertAfter ? target.nextSibling : target)
  }

  drop(event) {
    if (!this.draggedItem) return

    event.preventDefault()
    this.dropped = true
    this.saveOrder()
  }

  dragend() {
    if (!this.draggedItem) return

    this.draggedItem.classList.remove("opacity-50")
    if (!this.dropped) this.restoreOriginalOrder()
    this.draggedItem = null
    this.originalIds = null
  }

  keydown(event) {
    if (!["ArrowUp", "ArrowDown"].includes(event.key)) return

    const item = event.currentTarget.closest("[data-milestone-item-sort-target='item']")
    const sibling = event.key === "ArrowUp" ? item.previousElementSibling : item.nextElementSibling
    if (!sibling?.matches("[data-milestone-item-sort-target='item']")) return

    event.preventDefault()
    if (event.key === "ArrowUp") sibling.before(item)
    else sibling.after(item)
    this.saveOrder()
    event.currentTarget.focus()
  }

  saveOrder() {
    const itemIds = this.itemTargets.map((item) => item.dataset.itemId)
    this.statusTarget.textContent = "Saving item order…"
    this.saveQueue = (this.saveQueue || Promise.resolve()).then(() => this.persistOrder(itemIds))
  }

  async persistOrder(itemIds) {
    const csrfToken = document.querySelector("meta[name='csrf-token']")?.content
    const headers = { "Accept": "application/json", "Content-Type": "application/json" }
    if (csrfToken) headers["X-CSRF-Token"] = csrfToken

    try {
      const response = await fetch(this.urlValue, {
        method: "PATCH",
        headers,
        body: JSON.stringify({ item_ids: itemIds })
      })

      if (response.ok) {
        this.statusTarget.textContent = "Item order saved."
      } else {
        this.handleSaveFailure()
      }
    } catch {
      this.handleSaveFailure()
    }
  }

  handleSaveFailure() {
    if (this.hasStatusTarget) {
      this.statusTarget.textContent = "Could not save item order. Refreshing…"
    }
    window.location.reload()
  }

  restoreOriginalOrder() {
    if (!this.originalIds) return

    const itemsById = Object.fromEntries(this.itemTargets.map((item) => [item.dataset.itemId, item]))
    this.originalIds.forEach((id) => this.element.insertBefore(itemsById[id], this.statusTarget))
  }
}
