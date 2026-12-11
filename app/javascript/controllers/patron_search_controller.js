import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["manual", "chooser", "query", "results", "status"]
  static values = { url: String }

  connect() {
    this.manualTarget.hidden = this.manualTarget.disabled = true
    this.chooserTarget.hidden = this.chooserTarget.disabled = false
    this.statusTarget.hidden = false
  }

  disconnect() {
    this.cancel()
  }

  cancel() {
    clearTimeout(this.timer)
    this.request?.abort()
  }

  changed() {
    this.cancel()
    this.resultsTarget.replaceChildren(new Option("Choose a patron", ""))
    if (this.queryTarget.value.trim().length < 2) {
      this.statusTarget.textContent = "Enter at least two characters, then choose a patron."
      return
    }
    this.statusTarget.textContent = "Searching…"
    this.timer = setTimeout(() => this.search(), 250)
  }

  async search() {
    this.cancel()
    const query = this.queryTarget.value.trim()
    if (query.length < 2) return

    const request = new AbortController()
    this.request = request
    try {
      const response = await fetch(this.urlValue, {
        method: "POST", signal: request.signal,
        headers: { "Content-Type": "application/json", "Accept": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" },
        body: JSON.stringify({ patron_search: query })
      })
      if (!response.ok || response.redirected) throw new Error()
      const { patrons, more } = await response.json()
      if (request.signal.aborted) return
      const choices = patrons.map(patron => new Option(`${patron.name || "Unnamed patron"} — ${patron.email}`, patron.id))
      this.resultsTarget.replaceChildren(new Option("Choose a patron", ""), ...choices)
      if (more) {
        this.statusTarget.textContent = `Showing the first ${choices.length} matches. Refine your search for more.`
      } else if (choices.length) {
        this.statusTarget.textContent = `${choices.length} ${choices.length === 1 ? "match" : "matches"}. Choose a patron.`
      } else {
        this.statusTarget.textContent = "No matching patrons."
      }
    } catch {
      if (!request.signal.aborted) this.statusTarget.textContent = "Search unavailable. Press Enter in the search field to retry."
    }
  }
}
