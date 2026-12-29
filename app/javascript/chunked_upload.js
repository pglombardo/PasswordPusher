const DEFAULT_RETRIES = 3
const STORAGE_PREFIX = "pwpush-chunked:"

function csrfToken() {
  return document.querySelector('meta[name="csrf-token"]')?.content
}

function jsonHeaders() {
  return {
    "Content-Type": "application/json",
    Accept: "application/json",
    "X-CSRF-Token": csrfToken() || ""
  }
}

async function api(url, options = {}) {
  const headers = { ...jsonHeaders(), ...(options.headers || {}) }
  const response = await fetch(url, {
    credentials: "same-origin",
    ...options,
    headers
  })

  if (response.status === 204) return null

  const body = await response.json().catch(() => ({}))
  if (!response.ok) {
    const error = new Error(body.error || `Request failed (${response.status})`)
    error.status = response.status
    error.body = body
    throw error
  }
  return body
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms))
}

function fileKey(file) {
  return `${file.name}:${file.size}:${file.lastModified}`
}

function storedSignedId(file) {
  try {
    return sessionStorage.getItem(STORAGE_PREFIX + fileKey(file))
  } catch (_error) {
    return null
  }
}

function storeSignedId(file, signedId) {
  try {
    sessionStorage.setItem(STORAGE_PREFIX + fileKey(file), signedId)
  } catch (_error) {
    // Private mode or quota — in-memory session still works.
  }
}

function clearStoredSignedId(file) {
  try {
    sessionStorage.removeItem(STORAGE_PREFIX + fileKey(file))
  } catch (_error) {
    // Ignore storage failures.
  }
}

function clearStoredSignedIdMatching(signedId) {
  if (!signedId) return
  try {
    for (let index = sessionStorage.length - 1; index >= 0; index -= 1) {
      const key = sessionStorage.key(index)
      if (key?.startsWith(STORAGE_PREFIX) && sessionStorage.getItem(key) === signedId) {
        sessionStorage.removeItem(key)
      }
    }
  } catch (_error) {
    // Ignore storage failures.
  }
}

function putChunk(url, blob, { signedId, offset, onProgress, signal }) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest()
    xhr.open("PUT", url)
    xhr.timeout = 0
    xhr.setRequestHeader("Accept", "application/json")
    xhr.setRequestHeader("Content-Type", "application/octet-stream")
    xhr.setRequestHeader("X-CSRF-Token", csrfToken() || "")
    xhr.setRequestHeader("X-Pwp-Signed-Id", signedId)
    xhr.setRequestHeader("Upload-Offset", String(offset))

    const abort = () => {
      xhr.abort()
    }

    if (signal) {
      if (signal.aborted) {
        reject(Object.assign(new Error("aborted"), { name: "AbortError" }))
        return
      }
      signal.addEventListener("abort", abort, { once: true })
    }

    xhr.upload.onprogress = (event) => {
      if (event.lengthComputable && onProgress) onProgress(event.loaded)
    }
    xhr.onload = () => {
      let body = {}
      try {
        body = JSON.parse(xhr.responseText || "{}")
      } catch (_error) {
        body = {}
      }
      if (xhr.status >= 200 && xhr.status < 300) {
        resolve(body)
      } else {
        const error = new Error(body.error || `chunk upload failed: ${xhr.status}`)
        error.status = xhr.status
        error.body = body
        reject(error)
      }
    }
    xhr.onerror = () => reject(new Error("network error"))
    xhr.onabort = () => reject(Object.assign(new Error("aborted"), { name: "AbortError" }))
    xhr.ontimeout = () => reject(new Error("timeout"))
    xhr.send(blob)
  })
}

export class ChunkedUploader {
  constructor({ createUrl, statusUrl, chunksUrl, completeUrl, abortUrl }) {
    this.createUrl = createUrl
    this.statusUrl = statusUrl
    this.chunksUrl = chunksUrl
    this.completeUrl = completeUrl
    this.abortUrl = abortUrl
    this.sessions = new Map()
  }

  sessionFor(file) {
    return this.sessions.get(fileKey(file))
  }

  async start(file, chunkSize, { onProgress, signal } = {}) {
    let session = this.sessionFor(file)
    let stored = Boolean(session)
    try {
      if (!session) {
        session = await this.resumeOrCreate(file, signal)
        if (signal?.aborted) {
          await this.abortSession(session, file)
          throw Object.assign(new Error("aborted"), { name: "AbortError" })
        }
        this.sessions.set(fileKey(file), session)
        stored = true
      }

      const size = session.chunk_size || chunkSize
      let offset = session.offset || 0

      const report = (extra = 0) => {
        const loaded = Math.min(file.size, offset + extra)
        if (onProgress) onProgress(file.size === 0 ? 100 : (loaded / file.size) * 100, loaded)
      }
      report()

      while (offset < file.size) {
        if (signal?.aborted) {
          throw Object.assign(new Error("aborted"), { name: "AbortError" })
        }
        const end = Math.min(offset + size, file.size)
        const slice = file.slice(offset, end)
        const result = await this.uploadChunk(file, session, offset, slice, {
          signal,
          onProgress: (loaded) => report(loaded)
        })
        offset = result.offset
        session.offset = offset
        report()
      }

      const completed = await api(this.completeUrl, {
        method: "POST",
        body: JSON.stringify({ signed_id: session.signed_id }),
        signal
      })

      this.sessions.delete(fileKey(file))
      clearStoredSignedId(file)
      return completed
    } catch (error) {
      if (session?.signed_id && !stored) {
        await this.abortSession(session, file)
      }
      throw error
    }
  }

  async resumeOrCreate(file, signal) {
    const existingId = storedSignedId(file)
    if (existingId) {
      try {
        const status = await api(this.statusUrl, {
          signal,
          headers: { "X-Pwp-Signed-Id": existingId }
        })
        if (status?.signed_id) return status
      } catch (error) {
        if (error.name === "AbortError") throw error
        clearStoredSignedId(file)
      }
    }

    const created = await api(this.createUrl, {
      method: "POST",
      body: JSON.stringify({
        filename: file.name,
        byte_size: file.size,
        content_type: file.type || "application/octet-stream"
      }),
      signal
    })
    storeSignedId(file, created.signed_id)
    return created
  }

  async uploadChunk(file, session, offset, slice, { signal, onProgress }) {
    let lastError
    for (let attempt = 0; attempt < DEFAULT_RETRIES; attempt += 1) {
      try {
        const result = await putChunk(this.chunksUrl, slice, {
          signedId: session.signed_id,
          offset,
          onProgress,
          signal
        })
        this.adoptSignedId(session, file, result.signed_id)
        return result
      } catch (error) {
        if (error.name === "AbortError") throw error
        if (error.status === 409 && Number.isInteger(error.body?.offset)) {
          this.adoptSignedId(session, file, error.body?.signed_id)
          return { offset: error.body.offset, signed_id: error.body?.signed_id }
        }
        lastError = error
        await sleep(500 * (2 ** attempt))
      }
    }
    throw lastError
  }

  adoptSignedId(session, file, signedId) {
    if (!signedId || !session) return
    session.signed_id = signedId
    if (file) storeSignedId(file, signedId)
  }

  async abortSession(session, file) {
    if (file) clearStoredSignedId(file)
    else clearStoredSignedIdMatching(session?.signed_id)
    if (!session?.signed_id) return
    try {
      await api(this.abortUrl, {
        method: "POST",
        body: JSON.stringify({ signed_id: session.signed_id })
      })
    } catch (_error) {
      // The upload may already have been aborted.
    }
  }

  async abortAll() {
    const entries = [...this.sessions.entries()]
    this.sessions.clear()
    await Promise.allSettled(entries.map(([key, session]) => {
      try {
        sessionStorage.removeItem(STORAGE_PREFIX + key)
      } catch (_error) {
        // Ignore storage failures.
      }
      return this.abortSession(session)
    }))
  }
}

export { fileKey }
