import assert from 'node:assert/strict'
import crypto from 'node:crypto'
import test from 'node:test'
import handler from './api/feedback.js'
import { crashSignature, describe, file, MAX_BYTES, readReport, titleOf } from './lib/feedback.js'

const b64 = (value) => Buffer.from(value).toString('base64')
const crashJSON = (build = '57', offset = 100) => JSON.stringify({ crashDiagnostics: [{
  diagnosticMetaData: { appBuildVersion: build, exceptionType: 1, signal: 11 },
  callStackTree: { callStacks: [
    { threadAttributed: false, callStackRootFrames: [{ binaryName: 'Hermit', offsetIntoBinaryTextSegment: 1 }] },
    { threadAttributed: true, callStackRootFrames: [{ binaryName: 'UIKitCore', offsetIntoBinaryTextSegment: 5, subFrames: [
      { binaryName: 'Hermit', offsetIntoBinaryTextSegment: offset }] }] }] } }] })
const make = (more = {}) => ({ id: crypto.randomUUID(), kind: 'problem', text: 'It froze\nwhen I tapped Send', version: '1.5', build: '57',
  device: 'iPhone18,1', system: 'iOS 27.1', source: 'TestFlight', ...more })
const read = (more) => readReport(make(more)).report

/** Stands in for Linear: remembers what was made, and answers as it does. */
function linear({ teams = [{ id: 't', key: 'ABC' }], fail } = {}) {
  const made = { issues: [], comments: [], puts: [] }
  const answer = (data) => ({ ok: true, json: async () => ({ data }) })
  const get = async (url, options) => {
    if (url !== 'https://api.linear.app/graphql') {
      made.puts.push({ url, headers: options.headers, size: options.body.length })
      return { ok: fail !== 'put' }
    }
    assert.equal(options.headers.authorization, 'k')
    const { query, variables } = JSON.parse(options.body)
    if (fail === 'all') return { ok: true, json: async () => ({ errors: [{ message: 'secret detail' }] }) }
    if (query.includes('comments(')) return answer({ issues: { nodes: made.issues.filter((one) => one.id === variables.id) }, comments: { nodes: made.comments.filter((one) => one.id === variables.id) } })
    if (query.includes('teams(')) return answer({ teams: { nodes: teams } })
    if (query.includes('fileUpload')) return answer({ fileUpload: { uploadFile: { uploadUrl: 'https://up.example/1', assetUrl: `https://files.example/${variables.name}`, headers: [{ key: 'x-goog', value: '1' }] } } })
    if (query.includes('issueLabels')) return answer({ issueLabels: { nodes: [{ id: `label-${variables.name}` }] } })
    if (query.includes('contains')) return answer({ issues: { nodes: made.issues.filter((one) => one.description.includes(variables.mark)) } })
    if (query.includes('issueCreate')) { made.issues.push(variables.input); return answer({ issueCreate: { success: true } }) }
    if (query.includes('commentCreate')) { made.comments.push(variables.input); return answer({ commentCreate: { success: true } }) }
    throw new Error(query)
  }
  return { made, send: (report, team) => file(report, { key: 'k', team, fetch: get }) }
}

test('a report becomes one issue, however often it is sent', async () => {
  const { made, send } = linear()
  const report = read({ reply: 'pat@example.com', files: [{ name: 'screenshot.png', data: Buffer.from([0x89, 0x50, 0x4e, 0x47, 1]).toString('base64') }] })
  assert.equal(await send(report), 'filed')
  assert.equal(await send(report), 'already')
  assert.equal(made.issues.length, 1)
  const [issue] = made.issues
  assert.equal(issue.title, 'It froze')
  assert.equal(issue.teamId, 't')
  assert.deepEqual(issue.labelIds, ['label-Bug'])
  assert.match(issue.description, /> It froze\n> when I tapped Send/)
  assert.match(issue.description, /Hermit 1\.5 \(57\) · iPhone18,1 · iOS 27\.1 · TestFlight/)
  assert.match(issue.description, /Reply to: pat@example\.com/)
  assert.match(issue.description, /!\[screenshot\.png\]\(https:\/\/files\.example\/screenshot\.png\)/)
  assert.equal(made.puts[0].headers['x-goog'], '1')
})

test('the same crash is grouped, and another build or place is not', async () => {
  const { made, send } = linear()
  const crash = (...args) => read({ kind: 'crash', text: '', files: [{ name: 'crash-1.json', data: b64(crashJSON(...args)) }] })
  assert.equal(await send(crash()), 'filed')
  const again = crash()
  assert.equal(await send(again), 'grouped')
  assert.equal(await send(again), 'already')
  assert.equal(await send(crash('58')), 'filed')
  assert.equal(await send(crash('57', 101)), 'filed')
  assert.equal(made.issues.length, 3)
  assert.equal(made.comments.length, 1)
})

test('ideas and questions are told apart', async () => {
  const { made, send } = linear()
  await send(read({ kind: 'idea', text: 'Folders' }))
  await send(read({ kind: 'question', text: 'Where is my key?' }))
  assert.deepEqual(made.issues[0].labelIds, ['label-Feature'])
  assert.deepEqual(made.issues[1].labelIds, [])
  assert.equal(made.issues[1].title, 'Question: Where is my key?')
})

test('it never guesses between teams', async () => {
  const two = [{ id: 'a', key: 'ABC' }, { id: 'b', key: 'XYZ' }]
  await assert.rejects(linear({ teams: two }).send(read()), /no team/)
  const { made, send } = linear({ teams: two })
  await send(read(), 'XYZ')
  assert.equal(made.issues[0].teamId, 'b')
})

test('a refusal files nothing and says nothing of why', async () => {
  await assert.rejects(linear({ fail: 'all' }).send(read()), (error) => !error.message.includes('secret'))
  const broken = linear({ fail: 'put' })
  await assert.rejects(broken.send(read({ files: [{ name: 'a.json', data: b64('{}') }] })), /upload refused/)
  assert.equal(broken.made.issues.length, 0)
})

test('what is not a report is refused', () => {
  const refused = (more) => readReport(make(more)).problem
  assert.equal(readReport(null).problem, 'invalid request')
  assert.ok(refused({ id: 'x' }))
  assert.ok(refused({ kind: 'toString' }))
  assert.ok(refused({ text: '  ' }))
  assert.ok(refused({ text: 'x'.repeat(8001) }))
  assert.ok(refused({ reply: 'not an address' }))
  assert.ok(refused({ files: [{ name: '../a', data: b64('{}') }] }))
  assert.ok(refused({ files: [{ name: 'a](https', data: b64('{}') }] }))
  assert.ok(refused({ files: [{ name: 'a.bin', data: Buffer.from([0, 1, 2]).toString('base64') }] }))
  assert.ok(refused({ files: Array(8).fill({ name: 'a.json', data: b64('{}') }) }))
  assert.ok(refused({ files: [{ name: 'a.txt', data: b64('x'.repeat(MAX_BYTES + 1)) }] }))
  assert.equal(refused(), undefined)
})

test('odd crash files are survived', () => {
  for (const value of ['null', '[]', '{"crashDiagnostics":[]}', '{"crashDiagnostics":[{"callStackTree":{"callStacks":5}}]}', '{"crashDiagnostics":[{"callStackTree":{"callStacks":[null]}}]}']) {
    assert.equal(crashSignature([{ type: 'application/json', data: Buffer.from(value) }]), null)
  }
  assert.equal(titleOf(read({ kind: 'crash', text: '' }), null), 'Crash in build 57')
  assert.match(describe(read({ version: 'a\nb' }), [], null), /Hermit a b/)
})

test('the endpoint is shut without a key and stops a flood', async () => {
  const call = async (body) => {
    const out = {}
    const res = { status(code) { out.code = code; return this }, json(value) { out.body = value } }
    await handler({ method: 'POST', headers: { 'x-real-ip': '192.0.2.1' }, body }, res)
    return out.code
  }
  delete process.env.LINEAR_API_KEY
  assert.equal(await call(make()), 503)
  process.env.LINEAR_API_KEY = 'k'
  for (let n = 0; n < 4; n += 1) assert.equal(await call({}), 400)
  assert.equal(await call({}), 429)
  delete process.env.LINEAR_API_KEY
})
