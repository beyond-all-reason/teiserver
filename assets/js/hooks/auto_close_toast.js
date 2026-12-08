// Used to toggle the command palette on pages where it is included. If the
// palette component is not included on the page this hook will not intercept
// the Ctrl + K event

// Written by Gemini
import { ViewHook } from "phoenix_live_view"

class AutoCloseToast extends ViewHook {
  mounted() {
    const delay = parseInt(this.el.dataset.timeout || "3500", 10)
    if (delay <= 0) return

    this.timer = setTimeout(() => {
      this.closeToast()
    }, delay)

    // Optional: pause dismissal while the user hovers over the toast
    this.onMouseEnter = () => clearTimeout(this.timer)
    this.onMouseLeave = () => {
      this.timer = setTimeout(() => this.closeToast(), delay)
    }

    this.el.addEventListener("mouseenter", this.onMouseEnter)
    this.el.addEventListener("mouseleave", this.onMouseLeave)
  }

  closeToast() {
    // Triggers the same click handler / push event your close button uses
    const dismissTarget = this.el.querySelector("[data-toast-dismiss]")
    if (dismissTarget) {
      dismissTarget.click()
      return
    }

    // Fallback: push a LiveView event or hide the element directly
    const eventName = this.el.dataset.dismissEvent
    if (eventName) {
      this.pushEvent(eventName, { id: this.el.id })
    } else {
      this.el.style.display = "none"
    }
  }

  destroyed() {
    clearTimeout(this.timer)
    this.el.removeEventListener("mouseenter", this.onMouseEnter)
    this.el.removeEventListener("mouseleave", this.onMouseLeave)
  }
}

export default AutoCloseToast