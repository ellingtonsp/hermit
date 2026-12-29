import crypto from 'node:crypto'
import { limiter } from '../lib/core.js'
import { file, readReport } from '../lib/feedback.js'

const salt = crypto.randomBytes(16)
const allowed = limiter(4)
const allowedInAll = limiter(30)

// A report someone chose to send. It goes to Linear and nowhere else: nothing is kept or logged here. The
// sender's address on the network is only counted, hashed with a salt that's gone when this instance is.
export default async function handler(req, res) {
  if (req.method !== 'POST') return res.status(405).json({ error: 'POST only' })
  if (!process.env.LINEAR_API_KEY) return res.status(503).json({ error: 'not set up' })
  const from = String(req.headers['x-real-ip'] ?? '')
  if (!allowed(crypto.createHash('sha256').update(salt).update(from).digest('hex')) || !allowedInAll('all')) {
    return res.status(429).json({ error: 'slow down' })
  }
  let body
  try {
    body = req.body
  } catch {
    return res.status(400).json({ error: 'invalid request' })
  }
  const { problem, report } = readReport(body)
  if (problem) return res.status(400).json({ error: problem })
  try {
    await file(report, { key: process.env.LINEAR_API_KEY, team: process.env.LINEAR_TEAM })
    res.status(200).json({ ok: true })
  } catch (error) {
    console.error(`feedback: ${['linear refused', 'no team', 'upload refused'].includes(error.message) ? error.message : error.name}`)
    res.status(502).json({ error: 'not filed' })
  }
}
