import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["groups"]
  static values = { rootPrefix: String }

  removeGroup(event) {
    event.currentTarget.closest("[data-proposal-group]")?.remove()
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
    row.innerHTML = `<input type="text" name="${group.dataset.prefix}[items][${key}][name]" required maxlength="160" placeholder="Add an actionable item" class="min-w-0 flex-1 rounded-xl border border-stone-300 bg-white px-4 py-2.5"><button type="button" class="px-2 text-sm font-bold text-red-600" aria-label="Remove milestone item" data-action="proposal-builder#removeItem">×</button>`
    items.append(row)
    row.querySelector("input").focus()
  }

  addGroup() {
    const key = this.uniqueKey()
    const prefix = `${this.rootPrefixValue}[${key}]`
    const group = document.createElement("section")
    group.className = "internal-panel border-2 border-stone-950 bg-white p-5 sm:p-7"
    group.dataset.proposalGroup = ""
    group.dataset.prefix = prefix
    group.innerHTML = `<div class="flex items-start gap-3"><div class="min-w-0 flex-1"><label class="text-xs font-black uppercase tracking-[0.14em] text-orange-600">New milestone</label><input type="text" name="${prefix}[name]" required maxlength="120" placeholder="Milestone name" class="mt-2 w-full rounded-xl border border-stone-300 px-4 py-3 text-lg font-black"></div><button type="button" class="mt-7 text-sm font-bold text-red-600 hover:underline" data-action="proposal-builder#removeGroup">Remove</button></div><div class="mt-5 grid gap-3" data-proposal-items></div><button type="button" class="mt-4 text-sm font-black text-blue-700 hover:underline" data-action="proposal-builder#addItem">+ Add milestone item</button>`
    this.groupsTarget.append(group)
    group.querySelector("input").focus()
  }

  uniqueKey() {
    return `${Date.now()}${Math.floor(Math.random() * 10000)}`
  }
}
