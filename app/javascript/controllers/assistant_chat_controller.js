import { Controller } from "@hotwired/stimulus"

// Chat del Asistente HANS. Envía texto y fotos (comprimidas en el navegador para que suban rápido
// desde el celular y pesen menos de 3 MB), y consulta el estado de la conversación mientras el
// asistente responde en segundo plano. Confirmar / Cancelar son formularios normales del servidor:
// la confirmación nunca depende de este script.
const MAX_SIDE = 1600
const MAX_BYTES = 2.8 * 1024 * 1024
const POLL_MS = 1500
const POLL_LIMIT_MS = 5 * 60 * 1000

export default class extends Controller {
  static targets = ["thread", "form", "input", "camera", "gallery", "previews", "submit", "error"]
  static values = { messagesUrl: String, statusUrl: String, state: String, maxImages: { type: Number, default: 4 } }

  connect() {
    this.files = []
    this.fitViewport = this.fitViewport.bind(this)
    this.fitViewport()
    window.visualViewport?.addEventListener("resize", this.fitViewport)
    window.visualViewport?.addEventListener("scroll", this.fitViewport)
    window.addEventListener("resize", this.fitViewport)
    this.scrollToBottom()
    if (this.stateValue === "thinking") this.startPolling()
  }

  disconnect() {
    this.stopPolling()
    window.visualViewport?.removeEventListener("resize", this.fitViewport)
    window.visualViewport?.removeEventListener("scroll", this.fitViewport)
    window.removeEventListener("resize", this.fitViewport)
  }

  // El chat ocupa exactamente el área visible. En el celular, cuando se abre el teclado, el
  // "visual viewport" se achica (y en iOS se desplaza): seguimos su alto y su posición para que
  // la barra de escritura quede siempre arriba del teclado y el último mensaje a la vista.
  fitViewport() {
    const viewport = window.visualViewport
    const height = viewport ? viewport.height : window.innerHeight
    const mobile = window.matchMedia("(max-width: 768px)").matches
    const topbar = document.querySelector(".topbar-hans")
    const offset = mobile ? (topbar?.offsetHeight || 0) : Math.max(0, this.element.getBoundingClientRect().top + window.scrollY)
    const style = this.element.style
    const wasAtBottom = this.isAtBottom()

    style.setProperty("--assistant-vvh", `${Math.round(height)}px`)
    style.setProperty("--assistant-offset", `${Math.round(offset)}px`)
    style.setProperty("--assistant-vv-top", mobile && viewport ? `${Math.round(viewport.offsetTop)}px` : "0px")
    if (wasAtBottom) this.scrollToBottom()
  }

  inputFocused() {
    // Al abrir el teclado: esperar a que termine la animación y bajar al último mensaje.
    setTimeout(() => { this.fitViewport(); this.scrollToBottom(true) }, 300)
  }

  isAtBottom() {
    if (!this.hasThreadTarget) return true
    const thread = this.threadTarget
    return thread.scrollHeight - thread.scrollTop - thread.clientHeight < 80
  }

  // --- Accesos rápidos y modificar ---------------------------------------------------------

  quick(event) {
    this.insertText(event.currentTarget.dataset.text)
  }

  modify() {
    this.inputTarget.placeholder = "Decime qué querés cambiar (ej. «que sean 30», «para el viernes»)"
    this.inputTarget.focus()
  }

  insertText(text) {
    this.inputTarget.value = text
    this.inputTarget.focus()
    this.inputTarget.setSelectionRange(text.length, text.length)
    this.autosize()
  }

  keydown(event) {
    // Enter envía en la computadora; en el celular Enter es salto de línea.
    const touch = window.matchMedia("(pointer: coarse)").matches
    if (event.key === "Enter" && !event.shiftKey && !touch) {
      event.preventDefault()
      this.formTarget.requestSubmit()
    }
  }

  autosize() {
    const input = this.inputTarget
    input.style.height = "auto"
    input.style.height = `${Math.min(input.scrollHeight, 160)}px`
  }

  // --- Fotos ---------------------------------------------------------------------------------

  openCamera() {
    this.cameraTarget.click()
  }

  openGallery() {
    this.galleryTarget.click()
  }

  async addFiles(event) {
    const picked = Array.from(event.target.files || [])
    event.target.value = ""
    this.hideError()

    for (const file of picked) {
      if (this.files.length >= this.maxImagesValue) {
        this.showError(`Podés adjuntar hasta ${this.maxImagesValue} fotos por mensaje.`)
        break
      }
      if (!file.type.startsWith("image/")) {
        this.showError("Solo se pueden adjuntar imágenes.")
        continue
      }
      try {
        const blob = await this.compress(file)
        this.files.push({ blob, url: URL.createObjectURL(blob) })
      } catch (error) {
        this.showError("No se pudo leer una de las fotos.")
      }
    }
    this.renderPreviews()
  }

  removeFile(event) {
    const index = Number(event.currentTarget.dataset.index)
    const [removed] = this.files.splice(index, 1)
    if (removed) URL.revokeObjectURL(removed.url)
    this.renderPreviews()
  }

  renderPreviews() {
    this.previewsTarget.innerHTML = ""
    this.files.forEach((file, index) => {
      const item = document.createElement("div")
      item.className = "assistant-preview"
      const img = document.createElement("img")
      img.src = file.url
      img.alt = "Foto a enviar"
      const remove = document.createElement("button")
      remove.type = "button"
      remove.textContent = "×"
      remove.setAttribute("aria-label", "Quitar foto")
      remove.dataset.index = index
      remove.dataset.action = "assistant-chat#removeFile"
      item.append(img, remove)
      this.previewsTarget.append(item)
    })
  }

  // Reduce la foto a 1600 px de lado mayor en JPEG. Una captura o un ticket se siguen leyendo bien.
  async compress(file) {
    const bitmap = await this.loadImage(file)
    const scale = Math.min(1, MAX_SIDE / Math.max(bitmap.width, bitmap.height))
    const canvas = document.createElement("canvas")
    canvas.width = Math.round(bitmap.width * scale)
    canvas.height = Math.round(bitmap.height * scale)
    const context = canvas.getContext("2d")
    context.fillStyle = "#ffffff"
    context.fillRect(0, 0, canvas.width, canvas.height)
    context.drawImage(bitmap, 0, 0, canvas.width, canvas.height)

    for (const quality of [0.85, 0.7, 0.55]) {
      const blob = await new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg", quality))
      if (blob && blob.size <= MAX_BYTES) return blob
    }
    throw new Error("La foto es demasiado grande")
  }

  loadImage(file) {
    if (window.createImageBitmap) {
      return createImageBitmap(file, { imageOrientation: "from-image" }).catch(() => this.loadImageElement(file))
    }
    return this.loadImageElement(file)
  }

  loadImageElement(file) {
    return new Promise((resolve, reject) => {
      const img = new Image()
      img.onload = () => resolve(img)
      img.onerror = reject
      img.src = URL.createObjectURL(file)
    })
  }

  // --- Envío y respuesta ---------------------------------------------------------------------

  async send(event) {
    event.preventDefault()
    if (this.sending) return

    const body = this.inputTarget.value.trim()
    if (!body && this.files.length === 0) return

    const data = new FormData()
    data.append("body", body)
    this.files.forEach((file, index) => data.append("images[]", file.blob, `foto-${index + 1}.jpg`))

    this.sending = true
    this.submitTarget.disabled = true
    this.hideError()

    try {
      const response = await fetch(this.messagesUrlValue, {
        method: "POST",
        body: data,
        headers: { "X-CSRF-Token": this.csrfToken(), Accept: "application/json" },
        credentials: "same-origin"
      })
      const payload = await response.json().catch(() => ({}))

      if (!response.ok || payload.ok === false) {
        this.showError(payload.error || "No se pudo enviar el mensaje. Probá de nuevo.")
        return
      }

      this.inputTarget.value = ""
      this.inputTarget.placeholder = "Escribí lo que necesitás…"
      this.anchorUsed = true
      this.autosize()
      this.files.forEach((file) => URL.revokeObjectURL(file.url))
      this.files = []
      this.renderPreviews()
      this.update(payload)
    } catch (error) {
      this.showError("No hay conexión. Revisá internet y probá de nuevo.")
    } finally {
      this.sending = false
      this.submitTarget.disabled = false
    }
  }

  update(payload) {
    if (payload.html !== undefined) {
      this.threadTarget.innerHTML = payload.html
      this.scrollToBottom(true)
    }
    this.stateValue = payload.state || "idle"
    if (this.stateValue === "thinking") {
      this.startPolling()
    } else {
      this.stopPolling()
    }
  }

  startPolling() {
    if (this.pollTimer) return
    this.pollStartedAt = Date.now()
    this.pollTimer = setInterval(() => this.poll(), POLL_MS)
  }

  stopPolling() {
    if (this.pollTimer) clearInterval(this.pollTimer)
    this.pollTimer = null
  }

  async poll() {
    if (Date.now() - this.pollStartedAt > POLL_LIMIT_MS) {
      this.stopPolling()
      this.showError("El asistente está tardando demasiado. Recargá la página en un rato.")
      return
    }
    if (this.polling) return
    this.polling = true
    try {
      const response = await fetch(this.statusUrlValue, { headers: { Accept: "application/json" }, credentials: "same-origin" })
      if (!response.ok) return
      const payload = await response.json()
      if (payload.state !== "thinking") this.update(payload)
    } catch (error) {
      // Sin conexión momentánea: se reintenta en la próxima vuelta.
    } finally {
      this.polling = false
    }
  }

  scrollToBottom(force = false) {
    if (!this.hasThreadTarget) return
    const thread = this.threadTarget
    const anchor = !force && !this.anchorUsed && window.location.hash && thread.querySelector(window.location.hash)
    if (anchor) {
      this.anchorUsed = true
      anchor.scrollIntoView({ block: "center" })
    } else {
      thread.scrollTop = thread.scrollHeight
    }
    // Las fotos cargan después: al terminar, volver a bajar si seguíamos al final.
    thread.querySelectorAll("img:not([data-scroll-bound])").forEach((img) => {
      img.dataset.scrollBound = "1"
      if (!img.complete) img.addEventListener("load", () => { thread.scrollTop = thread.scrollHeight }, { once: true })
    })
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.classList.remove("d-none")
  }

  hideError() {
    this.errorTarget.classList.add("d-none")
  }

  csrfToken() {
    return document.querySelector("meta[name='csrf-token']")?.content || ""
  }
}
