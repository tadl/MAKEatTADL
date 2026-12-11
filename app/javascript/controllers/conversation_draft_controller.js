import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["body", "staffNote", "status"]
  static values = { key: String }

  connect() {
    const draft = this.readDraft()
    if (!draft) return

    // Rails returns the submitted fields on validation errors and may have
    // made a message private because it contained a mention.
    if (this.bodyTarget.value && this.bodyTarget.value !== draft.body) return
    this.bodyTarget.value = draft.body
    if (this.staffNoteTarget.checked && !draft.staffNote) {
      this.save()
      return
    }
    this.staffNoteTarget.checked = draft.staffNote
    this.showStatus("Draft saved in this browser.")
  }

  save() {
    const body = this.bodyTarget.value
    try {
      if (body.length) {
        localStorage.setItem(this.keyValue, JSON.stringify({ body, staffNote: this.staffNoteTarget.checked }))
        this.showStatus("Draft saved in this browser.")
      } else {
        localStorage.removeItem(this.keyValue)
        this.showStatus("")
      }
    } catch {
      this.showStatus("Draft storage is unavailable in this browser.")
    }
  }

  sent({ detail: { success, fetchResponse, formSubmission } }) {
    // A login or session-expiry redirect can also end with HTTP 200.
    if (!success || !fetchResponse?.redirected || fetchResponse.location.href !== this.element.action) return

    const fields = formSubmission.body
    const draft = this.readDraft()
    // A newer edit in this tab or another tab belongs to the next message.
    if (!draft || draft.body !== fields.get("conversation[message_body]") ||
        draft.staffNote !== fields.getAll("conversation[staff_note_only]").includes("1")) return

    try {
      localStorage.removeItem(this.keyValue)
    } catch {
      this.showStatus("Draft storage is unavailable in this browser.")
    }
  }

  readDraft() {
    try {
      const draft = JSON.parse(localStorage.getItem(this.keyValue))
      if (typeof draft?.body === "string" && typeof draft.staffNote === "boolean") return draft
    } catch {
      // The composer still works when storage is blocked or contains invalid data.
    }
  }

  showStatus(message) {
    if (this.statusTarget.textContent !== message) this.statusTarget.textContent = message
  }
}
