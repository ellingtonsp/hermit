import { limiter, validatePush, verify } from '../lib/core.js'
import { send } from '../lib/apns.js'

const allowed = limiter()

// Holds nothing and logs nothing: no device list, and no message contents.
export default async function handler(req, res) {
  if (req.method !== 'POST') return res.status(405).json({ error: 'POST only' })
  const target = verify(req.body?.relay_token, process.env.RELAY_SECRET)
  if (!target) return res.status(401).json({ error: 'unauthorized' })
  const problem = validatePush(req.body)
  if (problem) return res.status(400).json({ error: problem })
  if (!allowed(target.device)) return res.status(429).json({ error: 'slow down' })
  try {
    const result = await send(target, req.body)
    res.status(result.status === 200 ? 200 : result.status === 410 ? 410 : 502).json({ apns: result.status, reason: result.reason })
  } catch {
    res.status(502).json({ error: 'apns unreachable' })
  }
}
