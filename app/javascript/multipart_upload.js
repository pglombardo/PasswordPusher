const DEFAULT_RETRIES = 3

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
  const response = await fetch(url, {
    credentials: "same-origin",
    headers: jsonHeaders(),
    ...options
  })

  if (response.status === 204) return null

  const body = await response.json().catch(() => ({}))
  if (!response.ok) {
    const error = new Error(body.error || `Request failed (${response.status})`)
    error.status = response.status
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

function partsFor(file, partSize) {
  const count = Math.max(1, Math.ceil(file.size / partSize))
  const parts = []
  for (let i = 0; i < count; i++) {
    const start = i * partSize
    const end = Math.min(start + partSize, file.size)
    parts.push({ number: i + 1, start, end, size: end - start })
  }
  return parts
}

function putPart(url, blob, { onProgress, signal }) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest()
    xhr.open("PUT", url)
    xhr.timeout = 0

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
      if (xhr.status >= 200 && xhr.status < 300) {
        const etag = xhr.getResponseHeader("ETag")
        if (!etag) {
          reject(new Error("missing ETag"))
          return
        }
        resolve(etag.replaceAll('"', ""))
      } else {
        reject(new Error(`part upload failed: ${xhr.status}`))
      }
    }
    xhr.onerror = () => reject(new Error("network error"))
    xhr.onabort = () => reject(Object.assign(new Error("aborted"), { name: "AbortError" }))
    xhr.ontimeout = () => reject(new Error("timeout"))
    xhr.send(blob)
  })
}

async function mapPool(items, limit, worker) {
  const results = new Array(items.length)
  let next = 0

  async function run() {
    while (next < items.length) {
      const index = next
      next += 1
      results[index] = await worker(items[index], index)
    }
  }

  const workers = Array.from({ length: Math.min(limit, items.length) }, run)
  await Promise.all(workers)
  return results
}

export class MultipartUploader {
  constructor({ createUrl, partsUrl, completeUrl, abortUrl, concurrency = 4 }) {
    this.createUrl = createUrl
    this.partsUrl = partsUrl
    this.completeUrl = completeUrl
    this.abortUrl = abortUrl
    this.concurrency = concurrency
    this.sessions = new Map()
  }

  sessionFor(file) {
    return this.sessions.get(fileKey(file))
  }

  async start(file, partSize, { onProgress, signal } = {}) {
    let session = this.sessionFor(file)
    let stored = Boolean(session)
    try {
      if (!session) {
        const created = await api(this.createUrl, {
          method: "POST",
          body: JSON.stringify({
            filename: file.name,
            byte_size: file.size,
            content_type: file.type || "application/octet-stream"
          }),
          signal
        })
        session = {
          ...created,
          etags: {},
          inFlight: {}
        }
        if (signal?.aborted) {
          await this.abortSession(session)
          throw Object.assign(new Error("aborted"), { name: "AbortError" })
        }
        this.sessions.set(fileKey(file), session)
        stored = true
      }

      const parts = partsFor(file, session.part_size || partSize)
      const pending = parts.filter((part) => !session.etags[part.number])
      let completedBytes = parts
        .filter((part) => session.etags[part.number])
        .reduce((sum, part) => sum + part.size, 0)

      const report = () => {
        const inFlightBytes = Object.values(session.inFlight).reduce((sum, loaded) => sum + loaded, 0)
        const loaded = Math.min(file.size, completedBytes + inFlightBytes)
        if (onProgress) onProgress((loaded / file.size) * 100, loaded)
      }
      report()

      await mapPool(pending, this.concurrency, async (part) => {
        session.inFlight[part.number] = 0
        const etag = await this.uploadPart(file, session, part, {
          signal,
          onProgress: (loaded) => {
            session.inFlight[part.number] = loaded
            report()
          }
        })
        session.etags[part.number] = etag
        completedBytes += part.size
        delete session.inFlight[part.number]
        report()
      })

      const completed = await api(this.completeUrl, {
        method: "POST",
        body: JSON.stringify({
          signed_id: session.signed_id,
          parts: parts.map((part) => ({
            part_number: part.number,
            etag: session.etags[part.number]
          }))
        }),
        signal
      })

      this.sessions.delete(fileKey(file))
      return completed
    } catch (error) {
      if (session?.signed_id && !stored) {
        await this.abortSession(session)
      }
      throw error
    }
  }

  async abortSession(session) {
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

  async uploadPart(file, session, part, { signal, onProgress }) {
    let lastError
    for (let attempt = 0; attempt < DEFAULT_RETRIES; attempt += 1) {
      try {
        const signed = await api(this.partsUrl, {
          method: "POST",
          body: JSON.stringify({
            signed_id: session.signed_id,
            part_numbers: [part.number]
          }),
          signal
        })
        const url = signed.parts[0].url
        const slice = file.slice(part.start, part.end)
        return await putPart(url, slice, { onProgress, signal })
      } catch (error) {
        if (error.name === "AbortError") throw error
        lastError = error
        await sleep(500 * (2 ** attempt))
      }
    }
    throw lastError
  }

  async abortAll() {
    const sessions = [...this.sessions.values()]
    this.sessions.clear()
    await Promise.allSettled(sessions.map((session) =>
      api(this.abortUrl, {
        method: "POST",
        body: JSON.stringify({ signed_id: session.signed_id })
      })
    ))
  }
}

export { fileKey, partsFor }
