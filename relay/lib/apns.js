import http2 from 'node:http2'
import { apnsJWT } from './core.js'

let cached = { token: null, at: 0 }

function authorization() {
  const now = Date.now()
  if (!cached.token || now - cached.at > 45 * 60 * 1000) {
    cached = { at: now, token: apnsJWT({ key: process.env.APNS_KEY.replace(/\\n/g, '\n'), keyId: process.env.APNS_KEY_ID, teamId: process.env.APNS_TEAM_ID }) }
  }
  return cached.token
}

export function send({ device, sandbox }, { type, payload, priority }) {
  const host = sandbox ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com'
  const topic = process.env.APNS_TOPIC + (type === 'liveactivity' ? '.push-type.liveactivity' : '')
  return new Promise((resolve, reject) => {
    const client = http2.connect(host)
    client.on('error', reject)
    const request = client.request({
      ':method': 'POST', ':path': `/3/device/${device}`, authorization: `bearer ${authorization()}`,
      'apns-topic': topic, 'apns-push-type': type, 'apns-priority': String(priority === 5 ? 5 : 10),
    })
    let status = 0
    let text = ''
    request.setEncoding('utf8')
    request.on('response', (headers) => { status = headers[':status'] })
    request.on('data', (chunk) => { text += chunk })
    request.on('end', () => {
      client.close()
      let reason
      try { reason = JSON.parse(text).reason } catch {}
      resolve({ status, reason })
    })
    request.on('error', reject)
    request.setTimeout(10000, () => request.close())
    request.end(JSON.stringify(payload))
  })
}
