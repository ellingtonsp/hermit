import { issue } from '../lib/core.js'

export default function handler(req, res) {
  if (req.method !== 'POST') return res.status(405).json({ error: 'POST only' })
  const token = issue(req.body?.token, req.body?.sandbox, process.env.RELAY_SECRET)
  if (!token) return res.status(400).json({ error: 'invalid token' })
  res.status(200).json({ relay_token: token })
}
