import * as ActiveStorage from "@rails/activestorage"
import { DirectUpload } from "@rails/activestorage"

import { Controller } from "@hotwired/stimulus"
import { MultipartUploader } from "multipart_upload"

let fileCount = 0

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
  }

  connect() {
    // Reset the file count
    fileCount = 0
    this.uploading = false
    this.uploadFinished = false
    this.form = this.element.closest("form")
    this.submitButton = this.form?.querySelector("[data-form-target='pushit']")
    this.originalSubmitHTML = this.submitButton?.innerHTML

    if (this.multipartEnabledValue) {
      this.uploader = new MultipartUploader({
        createUrl: this.createUrlValue,
        partsUrl: this.partsUrlValue,
        completeUrl: this.completeUrlValue,
        abortUrl: this.abortUrlValue,
        concurrency: this.concurrencyValue || 4
      })
      this.submitHandler = this.handleSubmit.bind(this)
      this.form.addEventListener("submit", this.submitHandler)
      this.beforeVisitHandler = this.handleBeforeVisit.bind(this)
      document.addEventListener("turbo:before-visit", this.beforeVisitHandler)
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

  addFile(event) {
    const originalInput = event.target
    const maxFiles = this.maxFilesValue
    const pickedFiles = Array.from(originalInput.files)

    if (pickedFiles.length > maxFiles || fileCount + pickedFiles.length > maxFiles) {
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
      fileCount += 1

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
    const maxFiles = this.maxFilesValue
    let text = fileCount + ` file(s) selected. You can upload up to ${maxFiles} files per push.`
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
    fileCount -= 1
    this.updateFilesFooter()
  }

  async handleSubmit(event) {
    if (this.uploadFinished) return
    event.preventDefault()
    event.stopImmediatePropagation()

    const files = this.selectedFiles()
    if (files.length === 0) {
      this.form.reportValidity()
      return
    }

    this.uploading = true
    this.abortController = new AbortController()
    this.showCancelButton()
    this.hideSelectedFiles()

    try {
      for (const [index, file] of files.entries()) {
        const signedId = await this.uploadFile(file, index)
        this.appendSignedId(signedId)
      }
      if (this.abortController?.signal.aborted) return
      this.disableFileInputs()
      this.uploadFinished = true
      this.uploading = false
      this.hideCancelButton()
      this.form.requestSubmit()
    } catch (error) {
      if (error.name !== "AbortError") {
        this.markUploadError(error.message)
      }
      this.uploading = false
      this.hideCancelButton()
    }
  }

  handleBeforeVisit(event) {
    if (!this.uploading || this.uploadFinished) return
    event.preventDefault()
    this.cancelUpload()
  }

  async cancelUpload(event) {
    if (event) event.preventDefault()
    if (this.abortController) this.abortController.abort()
    this.uploading = false
    if (this.uploader) await this.uploader.abortAll()
    this.hideCancelButton()
    this.markUploadError(this.cancelLabelValue)
  }

  selectedFiles() {
    return [...this.filesTarget.querySelectorAll("input[type=file]")]
      .flatMap((input) => [...input.files])
  }

  async uploadFile(file, index) {
    const barId = `multipart-${index}`
    this.ensureProgressBar(barId, file.name)

    if (this.partSizeValue > 0 && file.size >= this.partSizeValue) {
      const result = await this.uploader.start(file, this.partSizeValue, {
        signal: this.abortController.signal,
        onProgress: (percent) => this.setProgress(barId, percent)
      })
      this.setProgress(barId, 100)
      return result.signed_id
    }

    return this.directUpload(file, barId)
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

  ensureProgressBar(id, name) {
    if (document.getElementById(`progress-${id}`)) return

    const files = document.getElementById("selected-files")
    if (files) files.style.display = "none"

    const bars = document.getElementById("progress-bars")
    const li = document.createElement("li")
    li.classList = "list-group-item list-group-item-primary small"
    li.setAttribute("id", `progress-${id}`)

    const progress = document.createElement("div")
    progress.classList = "progress"
    progress.style = "height: 1.5rem"

    const progressBar = document.createElement("div")
    progressBar.classList = "progress-bar progress-bar-striped progress-bar-animated"
    progressBar.setAttribute("role", "progressbar")
    progressBar.setAttribute("aria-label", name)
    progressBar.setAttribute("aria-valuenow", "0")
    progressBar.setAttribute("aria-valuemin", "0")
    progressBar.setAttribute("aria-valuemax", "100")
    progressBar.setAttribute("style", "width: 0%")
    progressBar.setAttribute("id", `direct-upload-${id}`)

    const label = document.createElement("div")
    label.className = "small mb-1 text-truncate"
    label.textContent = name

    progress.append(progressBar)
    li.append(label)
    li.append(progress)
    bars.append(li)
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

  showCancelButton() {
    let button = document.getElementById("multipart-cancel")
    if (!button) {
      button = document.createElement("button")
      button.type = "button"
      button.id = "multipart-cancel"
      button.className = "btn btn-outline-danger mt-2"
      button.dataset.action = "multi-upload#cancelUpload"
      button.textContent = this.cancelLabelValue
      const cardBody = this.element.querySelector(".file")?.parentNode || this.element
      cardBody.append(button)
    }
    button.classList.remove("d-none")
    if (this.submitButton) {
      this.submitButton.disabled = true
      this.submitButton.innerText = this.uploadingLabelValue
    }
  }

  hideCancelButton() {
    const button = document.getElementById("multipart-cancel")
    if (button) button.classList.add("d-none")
    if (this.submitButton && !this.uploadFinished) {
      this.submitButton.disabled = false
      if (this.originalSubmitHTML) this.submitButton.innerHTML = this.originalSubmitHTML
    }
  }
}
