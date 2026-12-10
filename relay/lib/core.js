import crypto from 'node:crypto'

const b64 = (data) => Buffer.from(data).toString('base64url')
export const MAX_PAYLOAD = 4096

function hmac(text, secret) {
  return crypto.createHmac('sha256', secret).update(text).digest('base64url')
}

/** A token the relay can verify later without storing anything. Only someone who knows a device's token can get one. */
export function issue(device, sandbox, secret) {
  if (typeof device !== 'string' || !/^[0-9a-f]{32,200}$/.test(device)) return null
  const body = b64(JSON.stringify({ d: device, s: Boolean(sandbox) }))
  return `${body}.${hmac(body, secret)}`
}

export function verify(token, secret) {
  if (typeof token !== 'string') return null
  const [body, signature, extra] = token.split('.')
  if (!body || !signature || extra !== undefined) return null
  const expected = Buffer.from(hmac(body, secret))
  const given = Buffer.from(signature)
  if (expected.length !== given.length || !crypto.timingSafeEqual(expected, given)) return null
  try {
    const { d, s } = JSON.parse(Buffer.from(body, 'base64url').toString())
    return { device: d, sandbox: Boolean(s) }
  } catch {
    return null
  }
}

export function apnsJWT({ key, keyId, teamId }, now = Math.floor(Date.now() / 1000)) {
  const unsigned = `${b64(JSON.stringify({ alg: 'ES256', kid: keyId }))}.${b64(JSON.stringify({ iss: teamId, iat: now }))}`
  const signature = crypto.sign('sha256', Buffer.from(unsigned), { key, dsaEncoding: 'ieee-p1363' })
  return `${unsigned}.${b64(signature)}`
}

/** One device may not flood. This resets when an instance recycles, which is fine for a safety valve. */
export function limiter(perMinute = 120, clock = () => Date.now()) {
  const counts = new Map()
  return (id) => {
    const minute = Math.floor(clock() / 60000)
    if (counts.size > 5000) counts.clear()
    const entry = counts.get(id)
    if (!entry || entry.minute !== minute) {
      counts.set(id, { minute, count: 1 })
      return true
    }
    entry.count += 1
    return entry.count <= perMinute
  }
}

export function validatePush(body) {
  if (!body || typeof body !== 'object') return 'invalid request'
  if (!['alert', 'liveactivity'].includes(body.type)) return 'invalid type'
  if (!body.payload || typeof body.payload !== 'object' || !body.payload.aps) return 'invalid payload'
  if (Buffer.byteLength(JSON.stringify(body.payload)) > MAX_PAYLOAD) return 'payload too large'
  return null
}
