import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["groups"]
  static values = { rootPrefix: String, reorderable: Boolean }

  connect() {
    this.updateMoveButtons()
  }

  removeGroup(event) {
    event.currentTarget.closest("[data-proposal-group]")?.remove()
    this.updateMoveButtons()
  }

  moveGroup(event) {
    const group = event.currentTarget.closest("[data-proposal-group]")
    if (!group) return

    const direction = event.currentTarget.dataset.moveDirection
    const sibling = direction === "up" ? group.previousElementSibling : group.nextElementSibling
    if (!sibling?.matches("[data-proposal-group]")) return

    if (direction === "up") {
      sibling.before(group)
    } else {
      sibling.after(group)
    }

    this.updateMoveButtons()
    event.currentTarget.focus()
  }

  removeItem(event) {
    event.currentTarget.closest("[data-proposal-item]")?.remove()
  }

  addItem(event) {
    const group = event.currentTarget.closest("[data-proposal-group]")
    const items = group.querySelector("[data-proposal-items]")
    const key = this.uniqueKey()
    const row = document.createElement("div")
    row.className = "flex gap-2"
    row.dataset.proposalItem = ""
    row.innerHTML = `<input type="hidden" name="${group.dataset.prefix}[items][${key}][operation]" value="New"><input type="text" name="${group.dataset.prefix}[items][${key}][name]" required maxlength="160" placeholder="Add an actionable item" class="min-w-0 flex-1 rounded-xl border border-stone-300 bg-white px-4 py-2.5"><button type="button" class="px-2 text-sm font-bold text-red-600" aria-label="Remove milestone item" data-action="proposal-builder#removeItem">×</button>`
    items.append(row)
    row.querySelector("input").focus()
  }

  addGroup() {
    const key = this.uniqueKey()
    const prefix = `${this.rootPrefixValue}[${key}]`
    const group = document.createElement("div")
    group.dataset.proposalGroup = ""
    group.dataset.prefix = prefix
    const content = `<input type="hidden" name="${prefix}[operation]" value="New"><div class="flex items-start gap-3"><div class="min-w-0 flex-1"><label class="text-xs font-black uppercase tracking-[0.14em] text-orange-600">New milestone</label><input type="text" name="${prefix}[name]" required maxlength="120" placeholder="Milestone name" class="mt-2 w-full rounded-xl border border-stone-300 px-4 py-3 text-lg font-black"></div><button type="button" class="mt-7 shrink-0 text-sm font-bold text-red-600 hover:underline" data-action="proposal-builder#removeGroup">Remove</button></div><div class="mt-5 grid gap-3" data-proposal-items></div><button type="button" class="mt-4 text-sm font-black text-blue-700 hover:underline" data-action="proposal-builder#addItem">+ Add milestone item</button>`
    if (this.reorderableValue) {
      group.className = "relative pl-12"
      group.innerHTML = `<section class="internal-panel border-2 border-stone-950 bg-white p-5 sm:p-7">${content}</section>${this.reorderControls()}`
    } else {
      group.className = "internal-panel border-2 border-stone-950 bg-white p-5 sm:p-7"
      group.innerHTML = content
    }
    this.groupsTarget.append(group)
    this.updateMoveButtons()
    group.querySelector("input").focus()
  }

  reorderControls() {
    const buttonClasses = "grid size-9 place-items-center rounded-full border-2 border-stone-950 bg-white text-base font-black hover:bg-stone-100 disabled:cursor-not-allowed disabled:border-stone-300 disabled:text-stone-300"
    return `<div class="absolute left-0 top-5 flex flex-col gap-1" aria-label="Reorder milestone"><button type="button" class="${buttonClasses}" aria-label="Move milestone up" data-move-direction="up" data-action="proposal-builder#moveGroup">↑</button><button type="button" class="${buttonClasses}" aria-label="Move milestone down" data-move-direction="down" data-action="proposal-builder#moveGroup">↓</button></div>`
  }

  updateMoveButtons() {
    if (!this.reorderableValue || !this.hasGroupsTarget) return

    const groups = Array.from(this.groupsTarget.children).filter((element) => element.matches("[data-proposal-group]"))
    groups.forEach((group, index) => {
      const up = group.querySelector("[data-move-direction='up']")
      const down = group.querySelector("[data-move-direction='down']")
      if (up) up.disabled = index === 0
      if (down) down.disabled = index === groups.length - 1
    })
  }

  uniqueKey() {
    return `${Date.now()}${Math.floor(Math.random() * 10000)}`
  }
}
