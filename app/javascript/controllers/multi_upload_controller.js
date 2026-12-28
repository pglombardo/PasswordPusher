import * as ActiveStorage from "@rails/activestorage"
import { DirectUpload } from "@rails/activestorage"

import { Controller } from "@hotwired/stimulus"
import { MultipartUploader } from "multipart_upload"
import { ChunkedUploader } from "chunked_upload"

function formatBytes(bytes, decimals = 2) {
  if (bytes === 0) return '0 Bytes'
  const k = 1024
  const dm = decimals < 0 ? 0 : decimals
  const sizes = ['Bytes', 'KB', 'MB', 'GB', 'TB', 'PB', 'EB', 'ZB', 'YB']
  const i = Math.floor(Math.log(bytes) / Math.log(k))
  return parseFloat((bytes / Math.pow(k, i)).toFixed(dm)) + ' ' + sizes[i]
}

export default class extends Controller {
  // Target contains the selected file list
  static targets = ["files"]

  static values = {
    maxFiles: Number,
    maxFileSize: { type: Number, default: 0 },
    maxFileSizeLabel: { type: String, default: "" },
    fileTooLargeMessage: { type: String, default: "" },
    multipartEnabled: { type: Boolean, default: false },
    partSize: { type: Number, default: 0 },
    concurrency: { type: Number, default: 4 },
    createUrl: { type: String, default: "" },
    partsUrl: { type: String, default: "" },
    completeUrl: { type: String, default: "" },
    abortUrl: { type: String, default: "" },
    cancelLabel: { type: String, default: "Cancel upload" },
    uploadingLabel: { type: String, default: "Uploading..." },
    pauseLabel: { type: String, default: "Pause" },
    resumeLabel: { type: String, default: "Resume" },
    pendingLabel: { type: String, default: "Pending" },
    chunkedEnabled: { type: Boolean, default: false },
    chunkSize: { type: Number, default: 0 },
    chunkedCreateUrl: { type: String, default: "" },
    chunkedStatusUrl: { type: String, default: "" },
    chunkedChunksUrl: { type: String, default: "" },
    chunkedCompleteUrl: { type: String, default: "" },
    chunkedAbortUrl: { type: String, default: "" },
  }

  connect() {
    this.fileCount = 0
    this.uploading = false
    this.uploadFinished = false
    this.canceled = false
    this.paused = false
    this.pauseWaiters = []
    this.form = this.element.closest("form")
    this.submitButton = this.form?.querySelector("[data-form-target='pushit']")
    this.originalSubmitHTML = this.submitButton?.innerHTML

    if (this.chunkedEnabledValue) {
      this.chunkedUploader = new ChunkedUploader({
        createUrl: this.chunkedCreateUrlValue,
        statusUrl: this.chunkedStatusUrlValue,
        chunksUrl: this.chunkedChunksUrlValue,
        completeUrl: this.chunkedCompleteUrlValue,
        abortUrl: this.chunkedAbortUrlValue
      })
      this.interceptSubmit()
    } else if (this.multipartEnabledValue) {
      this.uploader = new MultipartUploader({
        createUrl: this.createUrlValue,
        partsUrl: this.partsUrlValue,
        completeUrl: this.completeUrlValue,
        abortUrl: this.abortUrlValue,
        concurrency: this.concurrencyValue || 4
      })
      this.interceptSubmit()
    } else {
      ActiveStorage.start()
    }

    addEventListener("direct-upload:initialize", event => {
      const { target, detail } = event
      const { id, file } = detail

      const preExistingBar = document.getElementById(`progress-${id}`)
      if (preExistingBar) {
        preExistingBar.remove()
      }

      const files = document.getElementById("selected-files")
      files.style.display = "none"

      const bars = document.getElementById("progress-bars")
      const li = document.createElement("li")
      li.classList = 'list-group-item list-group-item-primary small'
      li.setAttribute("id", `progress-${id}`)

      const progress = document.createElement("div")
      progress.classList = 'progress'
      progress.style = 'height: 1.5rem'

      const progressBar = document.createElement("div")
      progressBar.classList = 'progress-bar progress-bar-striped progress-bar-animated'
      progressBar.setAttribute("role", "progressbar")
      progressBar.setAttribute("aria-label", file.name)
      progressBar.setAttribute("aria-valuenow", "0")
      progressBar.setAttribute("aria-valuemin", "0")
      progressBar.setAttribute("aria-valuemax", "100")
      progressBar.setAttribute("style", "width: 0%")
      progressBar.setAttribute("id", `direct-upload-${id}`)
      progressBar.append(file.name)

      progress.append(progressBar)
      li.append(progress)
      bars.append(li)
    })

    addEventListener("direct-upload:start", event => {
      const { id } = event.detail
      const element = document.getElementById(`direct-upload-${id}`)
      element.setAttribute("aria-valuenow", "0");
    })

    addEventListener("direct-upload:progress", event => {
      const { id, progress } = event.detail
      const progressElement = document.getElementById(`direct-upload-${id}`)
      progressElement.setAttribute("aria-valuenow", progress);
      progressElement.setAttribute("style", "width: " + progress + "%");
    })

    addEventListener("direct-upload:error", event => {
      event.preventDefault()
      const { id, error } = event.detail
      const element = document.getElementById(`direct-upload-${id}`)
      element.classList.add("bg-danger")
      element.setAttribute("aria-label", error)
    })

    addEventListener("direct-upload:end", event => {
      const { id } = event.detail
      const element = document.getElementById(`direct-upload-${id}`)
      element.setAttribute("aria-label", "Complete")
    })
  }

  disconnect() {
    if (this.submitHandler && this.form) {
      this.form.removeEventListener("submit", this.submitHandler)
    }
    if (this.beforeVisitHandler) {
      document.removeEventListener("turbo:before-visit", this.beforeVisitHandler)
    }
  }

  interceptSubmit() {
    this.submitHandler = this.handleSubmit.bind(this)
    this.form.addEventListener("submit", this.submitHandler)
    this.beforeVisitHandler = this.handleBeforeVisit.bind(this)
    document.addEventListener("turbo:before-visit", this.beforeVisitHandler)
  }

  addFile(event) {
    const originalInput = event.target
    const maxFiles = this.maxFilesValue
    const pickedFiles = Array.from(originalInput.files)

    if (pickedFiles.length > maxFiles || this.fileCount + pickedFiles.length > maxFiles) {
      alert(`You can only upload ${maxFiles} files at a time.`)
      event.preventDefault()
      event.stopPropagation()
      originalInput.value = ''
      return
    }

    if (this.maxFileSizeValue > 0) {
      for (const file of pickedFiles) {
        if (file.size > this.maxFileSizeValue) {
          this.showFileTooLarge(file.name)
          event.preventDefault()
          event.stopPropagation()
          originalInput.value = ''
          return
        }
      }
    }

    this.clearFileTooLarge()

    for (const file of pickedFiles) {
      this.fileCount += 1

      const dataTransfer = new DataTransfer()
      dataTransfer.items.add(file)

      const fileInput = originalInput.cloneNode()
      fileInput.files = dataTransfer.files
      fileInput.removeAttribute("required")
      fileInput.removeAttribute("id")
      fileInput.removeAttribute("data-action")
      fileInput.removeAttribute("style")
      fileInput.style.display = "none"

      const selectedFile = document.createElement("li")
      selectedFile.classList = "list-group-item selected-file list-group-item-primary small"
      selectedFile.append(fileInput)

      let trashIcon = document.createElement("em")
      trashIcon.classList = 'bi bi-trash me-2'

      let trashLink = document.createElement("a")
      trashLink.setAttribute('data-action', 'multi-upload#removeFile')
      trashLink.appendChild(trashIcon)
      selectedFile.appendChild(trashLink)

      let textElement = document.createTextNode(file.name + ' (' + formatBytes(file.size) + ')')
      selectedFile.appendChild(textElement)

      this.filesTarget.append(selectedFile)
    }

    originalInput.value = ""
    originalInput.removeAttribute("required")
    this.updateFilesFooter()
  }

  updateFilesFooter() {
    const footer = document.getElementById("file-count-footer")
    if (!footer) return
    const maxFiles = this.maxFilesValue
    let text = this.fileCount + ` file(s) selected. You can upload up to ${maxFiles} files per push.`
    if (this.maxFileSizeValue > 0 && this.maxFileSizeLabelValue) {
      text += ` Maximum size per file is ${this.maxFileSizeLabelValue}.`
    }
    footer.innerHTML = text
  }

  showFileTooLarge(filename) {
    const template = this.fileTooLargeMessageValue || "%{filename} is too large. Maximum size per file is %{size}."
    const message = template
      .replace("%{filename}", filename)
      .replace("%{size}", this.maxFileSizeLabelValue)

    const el = document.getElementById("file-size-error")
    if (el) {
      el.textContent = message
      el.classList.remove("d-none")
    } else {
      alert(message)
    }
  }

  clearFileTooLarge() {
    const el = document.getElementById("file-size-error")
    if (el) {
      el.textContent = ""
      el.classList.add("d-none")
    }
  }

  removeFile(event) {
    const listItem = event.target.parentNode.parentNode
    const list = listItem.parentNode

    list.removeChild(listItem)
    this.fileCount -= 1
    this.updateFilesFooter()
  }

  async handleSubmit(event) {
    if (this.uploadFinished) return

    const files = this.selectedFiles()
    if (files.length === 0) {
      // Edit with no new files, or let the browser show the required-file message.
      return
    }

    event.preventDefault()
    event.stopImmediatePropagation()

    this.uploading = true
    this.canceled = false
    this.paused = false
    this.abortController = new AbortController()
    this.beginUploadUi()
    this.hideSelectedFiles()
    this.prepopulateProgressBars(files)

    try {
      for (const [index, file] of files.entries()) {
        const signedId = await this.uploadFileWithPause(file, index)
        if (!this.uploading) return
        this.appendSignedId(signedId)
      }
      if (this.abortController?.signal.aborted && !this.paused) return
      this.disableFileInputs()
      this.uploadFinished = true
      this.uploading = false
      this.endUploadUi()
      this.form.requestSubmit()
    } catch (error) {
      this.uploading = false
      if (this.canceled) return
      if (error.name === "AbortError") {
        this.resetUploadUi()
        return
      }
      this.markUploadError(error.message)
      this.endUploadUi()
    }
  }

  handleBeforeVisit(event) {
    if (!this.uploading || this.uploadFinished) return
    event.preventDefault()
    this.cancelUpload()
  }

  async cancelUpload(event) {
    if (event) event.preventDefault()
    this.canceled = true
    this.paused = false
    this.resolvePauseWaiters()
    this.uploading = false
    if (this.abortController) this.abortController.abort()
    if (this.uploader) await this.uploader.abortAll()
    if (this.chunkedUploader) await this.chunkedUploader.abortAll()
    this.resetUploadUi()
  }

  pauseUpload(event) {
    if (event) event.preventDefault()
    if (!this.uploading || this.paused || this.uploadFinished) return
    this.paused = true
    if (this.abortController) this.abortController.abort()
    this.setPausedUi(true)
  }

  resumeUpload(event) {
    if (event) event.preventDefault()
    if (!this.paused) return
    this.paused = false
    this.abortController = new AbortController()
    this.setPausedUi(false)
    this.resolvePauseWaiters()
  }

  waitIfPaused() {
    if (!this.paused) return Promise.resolve()
    return new Promise((resolve) => this.pauseWaiters.push(resolve))
  }

  resolvePauseWaiters() {
    const waiters = this.pauseWaiters
    this.pauseWaiters = []
    waiters.forEach((resolve) => resolve())
  }

  async uploadFileWithPause(file, index) {
    while (this.uploading) {
      await this.waitIfPaused()
      if (!this.uploading) {
        throw Object.assign(new Error("aborted"), { name: "AbortError" })
      }
      try {
        return await this.uploadFile(file, index)
      } catch (error) {
        if (error.name === "AbortError" && this.paused) {
          continue
        }
        throw error
      }
    }
    throw Object.assign(new Error("aborted"), { name: "AbortError" })
  }

  selectedFiles() {
    return [...this.filesTarget.querySelectorAll("input[type=file]")]
      .flatMap((input) => [...input.files])
  }

  usesChunked(file) {
    return this.chunkedEnabledValue && this.chunkSizeValue > 0 && file.size >= this.chunkSizeValue
  }

  usesMultipart(file) {
    return this.multipartEnabledValue && this.partSizeValue > 0 && file.size >= this.partSizeValue
  }

  async uploadFile(file, index) {
    const barId = `multipart-${index}`
    const useChunked = this.usesChunked(file)
    this.activateProgressBar(barId, { chunked: useChunked })

    if (useChunked) {
      const result = await this.chunkedUploader.start(file, this.chunkSizeValue, {
        signal: this.abortController.signal,
        onProgress: (percent) => this.setProgress(barId, percent)
      })
      this.completeProgressBar(barId)
      return result.signed_id
    }

    if (this.usesMultipart(file)) {
      const result = await this.uploader.start(file, this.partSizeValue, {
        signal: this.abortController.signal,
        onProgress: (percent) => this.setProgress(barId, percent)
      })
      this.completeProgressBar(barId)
      return result.signed_id
    }

    const signedId = await this.directUpload(file, barId)
    this.completeProgressBar(barId)
    return signedId
  }

  directUpload(file, barId) {
    const input = this.form.querySelector("input[type=file][data-direct-upload-url]")
    const url = input?.dataset.directUploadUrl
    if (!url) throw new Error("Direct upload URL is missing")

    return new Promise((resolve, reject) => {
      const upload = new DirectUpload(file, url, {
        directUploadWillStoreFileWithXHR: (xhr) => {
          xhr.upload.addEventListener("progress", (event) => {
            if (event.lengthComputable) {
              this.setProgress(barId, (event.loaded / event.total) * 100)
            }
          })
        }
      })
      upload.create((error, blob) => {
        if (error) reject(error)
        else {
          this.setProgress(barId, 100)
          resolve(blob.signed_id)
        }
      })
    })
  }

  prepopulateProgressBars(files) {
    files.forEach((file, index) => {
      this.ensureProgressBar(`multipart-${index}`, file.name, { pending: true })
    })
  }

  ensureProgressBar(id, name, { pending = false } = {}) {
    if (document.getElementById(`progress-${id}`)) return

    const files = document.getElementById("selected-files")
    if (files) files.style.display = "none"

    const bars = document.getElementById("progress-bars")
    const li = document.createElement("li")
    li.className = "list-group-item list-group-item-primary small"
    li.id = `progress-${id}`

    const header = document.createElement("div")
    header.className = "d-flex flex-wrap align-items-center gap-2 mb-1 upload-card-header"

    const label = document.createElement("div")
    label.className = "small text-truncate min-w-0 flex-grow-1"
    label.textContent = name
    label.title = name

    header.append(label)
    if (pending) header.append(this.buildPendingBadge())

    const progress = document.createElement("div")
    progress.className = "progress"
    progress.style.height = "1.5rem"

    const progressBar = document.createElement("div")
    progressBar.className = "progress-bar"
    progressBar.setAttribute("role", "progressbar")
    progressBar.setAttribute("aria-label", name)
    progressBar.setAttribute("aria-valuenow", "0")
    progressBar.setAttribute("aria-valuemin", "0")
    progressBar.setAttribute("aria-valuemax", "100")
    progressBar.setAttribute("style", "width: 0%")
    progressBar.id = `direct-upload-${id}`

    progress.append(progressBar)
    li.append(header)
    li.append(progress)
    bars.append(li)
  }

  activateProgressBar(id, { chunked = false } = {}) {
    const li = document.getElementById(`progress-${id}`)
    if (!li) return

    document.querySelectorAll("#progress-bars .upload-active").forEach((element) => {
      element.classList.remove("upload-active")
    })
    li.classList.add("upload-active")
    this.setCardStatus(li, { chunked })

    const bar = document.getElementById(`direct-upload-${id}`)
    if (bar) bar.classList.add("progress-bar-striped", "progress-bar-animated")
  }

  completeProgressBar(id) {
    this.setProgress(id, 100)
    const li = document.getElementById(`progress-${id}`)
    if (!li) return

    li.classList.remove("upload-active")
    li.classList.add("upload-complete")
    this.setCardStatus(li, { complete: true })

    const bar = document.getElementById(`direct-upload-${id}`)
    if (bar) bar.classList.remove("progress-bar-striped", "progress-bar-animated")
  }

  setCardStatus(li, { chunked = false, complete = false } = {}) {
    const header = li.querySelector(".upload-card-header")
    if (!header) return
    header.querySelector(".upload-card-controls")?.remove()
    if (complete) {
      header.append(this.buildCompleteIndicator())
    } else {
      header.append(this.buildUploadControls({ chunked }))
    }
  }

  buildPendingBadge() {
    const controls = document.createElement("div")
    controls.className = "upload-card-controls flex-shrink-0 ms-auto"
    const badge = document.createElement("span")
    badge.className = "badge rounded-pill text-bg-light text-secondary border upload-pending"
    badge.textContent = this.pendingLabelValue
    controls.append(badge)
    return controls
  }

  buildCompleteIndicator() {
    const controls = document.createElement("div")
    controls.className = "upload-card-controls flex-shrink-0 ms-auto"
    const icon = document.createElement("em")
    icon.className = "bi bi-check-lg text-success"
    icon.setAttribute("aria-hidden", "true")
    controls.append(icon)
    return controls
  }

  buildUploadControls({ chunked }) {
    const controls = document.createElement("div")
    controls.className = "d-flex align-items-center gap-1 flex-shrink-0 ms-auto upload-card-controls"

    if (chunked) {
      controls.append(this.buildControlButton({
        className: "btn btn-sm btn-outline-dark py-0 px-2 chunked-pause",
        action: "multi-upload#pauseUpload",
        text: this.pauseLabelValue
      }))
      controls.append(this.buildControlButton({
        className: "btn btn-sm btn-outline-dark py-0 px-2 chunked-resume d-none",
        action: "multi-upload#resumeUpload",
        text: this.resumeLabelValue
      }))
    }

    controls.append(this.buildControlButton({
      className: "btn btn-sm btn-outline-danger py-0 px-2 upload-cancel",
      action: "multi-upload#cancelUpload",
      text: this.cancelLabelValue
    }))
    return controls
  }

  buildControlButton({ className, action, text }) {
    const button = document.createElement("button")
    button.type = "button"
    button.className = className
    button.dataset.action = action
    button.textContent = text
    return button
  }

  setProgress(id, percent) {
    const element = document.getElementById(`direct-upload-${id}`)
    if (!element) return
    const value = Math.min(100, Math.max(0, Math.round(percent)))
    element.setAttribute("aria-valuenow", value)
    element.setAttribute("style", `width: ${value}%`)
    if (value >= 100) element.setAttribute("aria-label", "Complete")
  }

  markUploadError(message) {
    const bars = document.getElementById("progress-bars")
    if (!bars) return
    bars.querySelectorAll(".progress-bar").forEach((element) => {
      element.classList.add("bg-danger")
      element.setAttribute("aria-label", message)
    })
    const el = document.getElementById("file-size-error")
    if (el) {
      el.textContent = message
      el.classList.remove("d-none")
    }
  }

  appendSignedId(signedId) {
    const input = document.createElement("input")
    input.type = "hidden"
    input.name = "push[files][]"
    input.value = signedId
    this.form.append(input)
  }

  disableFileInputs() {
    this.form.querySelectorAll("input[type=file]").forEach((input) => {
      input.disabled = true
    })
  }

  hideSelectedFiles() {
    const files = document.getElementById("selected-files")
    if (files) files.style.display = "none"
  }

  showSelectedFiles() {
    const files = document.getElementById("selected-files")
    if (files) files.style.removeProperty("display")
  }

  beginUploadUi() {
    if (this.submitButton) {
      this.submitButton.disabled = true
      this.submitButton.innerText = this.uploadingLabelValue
    }
  }

  endUploadUi() {
    document.querySelectorAll(".upload-cancel, .chunked-pause, .chunked-resume").forEach((element) => {
      element.classList.add("d-none")
    })
    this.restoreSubmitButton()
  }

  resetUploadUi() {
    this.clearProgressBars()
    this.removeAppendedSignedIds()
    this.clearUploadError()
    this.showSelectedFiles()
    this.restoreSubmitButton()
  }

  clearProgressBars() {
    const bars = document.getElementById("progress-bars")
    if (bars) bars.replaceChildren()
  }

  removeAppendedSignedIds() {
    this.form?.querySelectorAll('input[type="hidden"][name="push[files][]"]').forEach((input) => input.remove())
  }

  clearUploadError() {
    const el = document.getElementById("file-size-error")
    if (el) {
      el.textContent = ""
      el.classList.add("d-none")
    }
  }

  restoreSubmitButton() {
    if (this.submitButton && !this.uploadFinished) {
      this.submitButton.disabled = false
      if (this.originalSubmitHTML) this.submitButton.innerHTML = this.originalSubmitHTML
    }
  }

  setPausedUi(paused) {
    document.querySelectorAll(".chunked-pause").forEach((element) => {
      element.classList.toggle("d-none", paused)
    })
    document.querySelectorAll(".chunked-resume").forEach((element) => {
      element.classList.toggle("d-none", !paused)
    })
    document.querySelectorAll("#progress-bars .upload-active .progress-bar").forEach((element) => {
      element.classList.toggle("progress-bar-animated", !paused)
    })
  }
}
