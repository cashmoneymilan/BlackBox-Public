import { createHash } from 'node:crypto'
import { get, put } from '@vercel/blob'
import { pictureHandler } from '../store.mjs'

const digest = value => createHash('sha256').update(value).digest('hex')
const allowed = new Set(PICTURE_HASHES)
const storage = {
  async read(path) {
    const result = await get(path, {access: 'private', useCache: false})
    if (!result) return null
    if (result.statusCode !== 200 || !result.blob.etag) throw Error("Invalid read")
    const value = await new Response(result.stream).json()
    return {value, etag: result.blob.etag}
  },
  async write(path, value, etag) {
    await put(path, JSON.stringify(value), {
      access:'private', contentType:'application/json', addRandomSuffix:false,
      ...(etag ? {ifMatch:etag} : {allowOverwrite:false})
    })
  }
}
export default pictureHandler(storage,
  auth => typeof auth === 'string' && digest(auth) === 'WRITER_HASH',
  {has: key => typeof key === 'string' && /^[a-z0-9_-]{1,32}$/.test(key) && allowed.has(digest(key))})
