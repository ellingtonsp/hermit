import assert from 'node:assert/strict'
import crypto from 'node:crypto'
import test from 'node:test'
import { apnsJWT, issue, limiter, MAX_PAYLOAD, validatePush, verify } from './lib/core.js'

const device = 'ab'.repeat(32)

test('a token round trips', () => {
  assert.deepEqual(verify(issue(device, true, 's'), 's'), { device, sandbox: true })
})

test('a token from another secret or edited token fails', () => {
  const token = issue(device, false, 's')
  assert.equal(verify(token, 'other'), null)
  assert.equal(verify(token.replace(/^./, 'x'), 's'), null)
  assert.equal(verify('nonsense', 's'), null)
  assert.equal(verify(undefined, 's'), null)
})

test('only real looking device tokens are signed', () => {
  assert.equal(issue('not-hex', false, 's'), null)
  assert.equal(issue(undefined, false, 's'), null)
})

test('oversized and malformed pushes are refused', () => {
  assert.equal(validatePush({ type: 'alert', payload: { aps: {} } }), null)
  assert.ok(validatePush({ type: 'voip', payload: { aps: {} } }))
  assert.ok(validatePush({ type: 'alert', payload: {} }))
  assert.ok(validatePush({ type: 'alert', payload: { aps: { a: 'x'.repeat(MAX_PAYLOAD) } } }))
})

test('the limiter stops a flood and resets each minute', () => {
  let now = 0
  const allow = limiter(2, () => now)
  assert.equal(allow('a'), true)
  assert.equal(allow('a'), true)
  assert.equal(allow('a'), false)
  assert.equal(allow('b'), true)
  now = 60000
  assert.equal(allow('a'), true)
})

test('the Apple token is a verifiable ES256 signature', () => {
  const { privateKey, publicKey } = crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' })
  const jwt = apnsJWT({ key: privateKey.export({ type: 'pkcs8', format: 'pem' }), keyId: 'K', teamId: 'T' }, 100)
  const [head, body, signature] = jwt.split('.')
  assert.deepEqual(JSON.parse(Buffer.from(head, 'base64url')), { alg: 'ES256', kid: 'K' })
  assert.deepEqual(JSON.parse(Buffer.from(body, 'base64url')), { iss: 'T', iat: 100 })
  assert.ok(crypto.verify('sha256', Buffer.from(`${head}.${body}`), { key: publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(signature, 'base64url')))
})
