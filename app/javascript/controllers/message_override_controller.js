import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["enabled", "panel", "digest", "status", "editors", "template", "save", "retry"]
  static values = { url: String, fields: Array, labels: Object, revision: String }

  disconnect() {
    this.cancelRequest()
  }

  toggle() {
    this.cancelRequest()
    const enabled = this.enabledTarget.checked
    this.panelTarget.hidden = !enabled
    this.panelTarget.disabled = !enabled
    this.saveTarget.disabled = false
    if (enabled) this.refresh()
  }

  changed(event) {
    if (!this.enabledTarget.checked || !this.fieldNames.includes(event.target.name)) return
    this.cancelRequest()
    this.pending()
    this.timer = setTimeout(() => this.refresh(), 180)
  }

  guard(event) {
    if (this.enabledTarget.checked && !this.digestTarget.value) event.preventDefault()
  }

  get fieldNames() {
    return this.fieldsValue.map(field => `job[${field}]`)
  }

  cancelRequest() {
    clearTimeout(this.timer)
    this.request?.abort()
  }

  pending() {
    this.digestTarget.value = ""
    this.saveTarget.disabled = true
    this.retryTarget.hidden = true
    this.statusTarget.textContent = "Loading message preview…"
  }

  async refresh(event) {
    if (event?.currentTarget === this.retryTarget && this.needsReload) {
      window.location.reload()
      return
    }
    this.cancelRequest()
    this.pending()
    const request = new AbortController()
    this.request = request
    const job = {}
    for (const field of this.fieldsValue) {
      const input = this.element.elements.namedItem(`job[${field}]`)
      if (input) job[field] = input.value
    }

    try {
      const response = await fetch(this.urlValue, {
        method: "POST", signal: request.signal,
        headers: { "Content-Type": "application/json", "Accept": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" },
        body: JSON.stringify({ job, job_revision: this.revisionValue })
      })
      const preview = await response.json()
      if (request.signal.aborted) return
      this.needsReload = response.status === 409
      this.retryTarget.textContent = this.needsReload ? "Reload job" : "Retry preview"
      if (!response.ok) throw new Error(preview.error || "Couldn’t load the message preview.")
      this.showMessages(preview.messages)
      this.digestTarget.value = preview.digest
      this.saveTarget.disabled = false
    } catch (error) {
      if (request.signal.aborted) return
      this.statusTarget.textContent = error instanceof SyntaxError ? "Couldn’t load the message preview." : error.message
      this.retryTarget.hidden = false
    }
  }

  showMessages(messages) {
    const inputs = this.editorsTarget.querySelectorAll("textarea")
    const drafts = new Map(Array.from(inputs, input => [input.dataset.kind, input]))
    const editors = document.createDocumentFragment()
    let updated = false
    for (const [kind, body] of Object.entries(messages)) {
      const draft = drafts.get(kind)
      const field = this.templateTarget.content.cloneNode(true)
      const label = field.querySelector("label")
      const input = field.querySelector("textarea")
      input.id = label.htmlFor = `override-${kind}`
      label.textContent = this.labelsValue[kind]
      input.name = `message_override[messages][${kind}]`
      input.dataset.kind = kind
      input.dataset.defaultBody = body
      input.value = draft?.dataset.defaultBody === body ? draft.value : body
      if (draft && draft.dataset.defaultBody !== body) updated = true
      editors.append(field)
    }
    this.editorsTarget.replaceChildren(editors)
    if (!Object.keys(messages).length) {
      this.statusTarget.textContent = "These changes won’t send a patron message."
    } else {
      this.statusTarget.textContent = updated ? "Job details changed. Review the updated message before saving." : "Review the wording before saving."
    }
  }
}
