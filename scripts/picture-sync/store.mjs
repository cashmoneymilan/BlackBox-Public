// Store one versioned choice per opaque profile. A stale writer receives the winner.
export function pictureHandler(storage, authorized, allowed) {
  return async function handle(req, res) {
    res.setHeader("Cache-Control", "private, no-store")
    if (req.method !== "POST" || !authorized(req.headers.authorization)) return res.status(404).end()
    const input = req.body
    const valid = input && typeof input === "object" && !Array.isArray(input) &&
      Object.keys(input).every(k => ["viewer", "base", "picture"].includes(k)) &&
      typeof input.viewer === "string" && /^[0-9a-f]{64}$/.test(input.viewer)
    const writing = input?.picture !== undefined
    if (!valid || (writing
      ? !Number.isSafeInteger(input.base) || input.base < 0 || !allowed.has(input.picture)
      : input.base !== undefined)) return res.status(400).end()

    const path = "pictures/v1/" + input.viewer + ".json"
    try {
      let current = await storage.read(path)
      const revision = current?.value.revision ?? 0
      if (writing && input.base === revision && current?.value.picture !== input.picture) {
        const value = {revision: revision + 1, picture: input.picture}
        try {
          await storage.write(path, value, current?.etag)
          return res.status(200).json(value)
        } catch {
          // A competing writer can win even after the version check. Re-read only.
          current = await storage.read(path)
          if (!current || current.value.revision <= revision) return res.status(503).end()
        }
      }
      return res.status(200).json(current?.value ?? {revision:0, picture:""})
    } catch {
      return res.status(503).end()
    }
  }
}
