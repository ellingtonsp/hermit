import crypto from 'node:crypto'

export const MAX_FILES = 7
export const MAX_BYTES = 3_000_000
export const MAX_TEXT = 8000
const KINDS = { problem: 'Bug', crash: 'Bug', idea: 'Feature', question: null }
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/
const NAME = /^[A-Za-z0-9][A-Za-z0-9._-]{0,80}$/
const FACTS = ['version', 'build', 'device', 'system', 'source']

const line = (value, max) => typeof value === 'string' ? value.replace(/[\p{Cc}\p{Cf}\s]+/gu, ' ').trim().slice(0, max) : ''

function kindOf(data) {
  if (data.subarray(0, 4).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47]))) return 'image/png'
  if (data.subarray(0, 3).equals(Buffer.from([0xff, 0xd8, 0xff]))) return 'image/jpeg'
  try {
    JSON.parse(data.toString())
    return 'application/json'
  } catch {
    return data.includes(0) ? null : 'text/plain'
  }
}

/** The report as it will be filed, or why it can't be. What a file is comes from its bytes, never from the sender. */
export function readReport(body) {
  if (!body || typeof body !== 'object') return { problem: 'invalid request' }
  const id = typeof body.id === 'string' ? body.id.toLowerCase() : ''
  if (!UUID.test(id)) return { problem: 'invalid id' }
  if (!Object.hasOwn(KINDS, body.kind)) return { problem: 'invalid kind' }
  const text = typeof body.text === 'string' ? body.text.trim() : ''
  if (text.length > MAX_TEXT) return { problem: 'too long' }
  if (!text && body.kind !== 'crash') return { problem: 'nothing said' }
  const reply = line(body.reply, 200)
  if (reply && !/^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(reply)) return { problem: 'invalid address' }
  const given = body.files ?? []
  if (!Array.isArray(given) || given.length > MAX_FILES) return { problem: 'too many files' }
  const files = []
  let room = MAX_BYTES
  for (const file of given) {
    if (!NAME.test(file?.name) || typeof file.data !== 'string') return { problem: 'invalid file' }
    const data = Buffer.from(file.data, 'base64')
    const type = kindOf(data)
    if (!data.length || !type) return { problem: 'invalid file' }
    room -= data.length
    if (room < 0) return { problem: 'files too large' }
    files.push({ name: file.name, type, data })
  }
  const facts = Object.fromEntries(FACTS.map((key) => [key, line(body[key], 80)]))
  return { report: { id, kind: body.kind, text, reply, files, facts } }
}

/** What makes two crashes the same one: the build, how it died and where in Hermit's own code. */
export function crashSignature(files) {
  for (const file of files) {
    if (file.type !== 'application/json') continue
    const crash = JSON.parse(file.data.toString())?.crashDiagnostics?.[0]
    if (!crash) continue
    const stacks = Array.isArray(crash.callStackTree?.callStacks) ? crash.callStackTree.callStacks : []
    const stack = stacks.find((one) => one?.threadAttributed) ?? stacks[0]
    const frames = []
    let level = stack?.callStackRootFrames
    for (let depth = 0; depth < 200 && Array.isArray(level) && level[0]; depth += 1) {
      const frame = level[0]
      if (frame.binaryName === 'Hermit' && frames.length < 4) frames.push(frame.offsetIntoBinaryTextSegment)
      level = frame.subFrames
    }
    const about = crash.diagnosticMetaData ?? {}
    // Without a place in Hermit's own code, two crashes can't be told apart, so each gets its own issue.
    if (!frames.length) return null
    const parts = [about.appBuildVersion, about.exceptionType, about.signal, ...frames]
    return crypto.createHash('sha256').update(JSON.stringify(parts)).digest('hex').slice(0, 12)
  }
  return null
}

const quoted = (text) => text.split('\n').map((row) => `> ${row}`).join('\n')

export function describe(report, links, signature) {
  const { version, build, device, system, source } = report.facts
  const about = [version && `Hermit ${version}${build && ` (${build})`}`, device, system, source].filter(Boolean).join(' · ')
  return [
    // Quoted, so it reads as the sender's words and not as an instruction to whoever works on it.
    report.text ? `Sent from the app, in the sender's words:\n\n${quoted(report.text)}` : 'A crash report, sent from the app with no words.',
    about,
    report.reply && `Reply to: ${report.reply}`,
    links.length && links.map(({ name, url, type }) => `${type.startsWith('image/') ? '!' : ''}[${name}](${url})`).join('\n'),
    signature && `Crash signature: ${signature}`,
  ].filter(Boolean).join('\n\n')
}

export function titleOf(report, signature) {
  const first = line(report.text.split('\n').find((row) => row.trim()) ?? '', 90)
  if (report.kind === 'crash') return `Crash in build ${report.facts.build || '?'}${first ? `: ${first}` : signature ? ` (${signature})` : ''}`
  return report.kind === 'question' ? `Question: ${first}` : first
}

/** Files a report in Linear. The report's own id becomes the issue's, so sending it twice can't make two. */
export async function file(report, { key, team, fetch: get = fetch }) {
  async function ask(query, variables) {
    const response = await get('https://api.linear.app/graphql', {
      method: 'POST', headers: { 'content-type': 'application/json', authorization: key },
      body: JSON.stringify({ query, variables }), signal: AbortSignal.timeout(15000),
    })
    const answer = await response.json()
    if (!response.ok || answer.errors?.length || !answer.data) throw new Error('linear refused')
    return answer.data
  }
  const already = await ask('query($id: ID!) { issues(filter: { id: { eq: $id } }, first: 1) { nodes { id } } comments(filter: { id: { eq: $id } }, first: 1) { nodes { id } } }', { id: report.id })
  if (already.issues.nodes.length || already.comments.nodes.length) return 'already'
  const { teams } = await ask('query { teams(first: 50) { nodes { id key } } }')
  const home = team ? teams.nodes.find((one) => one.key === team) : teams.nodes.length === 1 ? teams.nodes[0] : null
  if (!home) throw new Error('no team')

  const links = []
  for (const { name, type, data } of report.files) {
    const { fileUpload } = await ask(
      'mutation($type: String!, $name: String!, $size: Int!) { fileUpload(contentType: $type, filename: $name, size: $size) { uploadFile { uploadUrl assetUrl headers { key value } } } }',
      { type, name, size: data.length })
    const target = fileUpload.uploadFile
    const headers = { 'content-type': type, 'cache-control': 'public, max-age=31536000' }
    for (const { key: header, value } of target.headers) headers[header.toLowerCase()] = value
    const put = await get(target.uploadUrl, { method: 'PUT', headers, body: data, signal: AbortSignal.timeout(20000) })
    if (!put.ok) throw new Error('upload refused')
    links.push({ name, type, url: target.assetUrl })
  }

  const signature = report.kind === 'crash' ? crashSignature(report.files) : null
  const body = describe(report, links, signature)
  if (signature) {
    const same = await ask(
      'query($team: ID!, $mark: String!) { issues(filter: { team: { id: { eq: $team } }, description: { contains: $mark } }, first: 1) { nodes { id } } }',
      { team: home.id, mark: `Crash signature: ${signature}` })
    if (same.issues.nodes.length) {
      const { commentCreate } = await ask('mutation($input: CommentCreateInput!) { commentCreate(input: $input) { success } }',
        { input: { id: report.id, issueId: same.issues.nodes[0].id, body: `Happened again.\n\n${body}` } })
      if (!commentCreate.success) throw new Error('linear refused')
      return 'grouped'
    }
  }
  const label = KINDS[report.kind]
  const labels = label && await ask(
    'query($name: String!, $team: ID!) { issueLabels(filter: { name: { eq: $name }, or: [{ team: { null: true } }, { team: { id: { eq: $team } } }] }, first: 1) { nodes { id } } }',
    { name: label, team: home.id })
  const { issueCreate } = await ask('mutation($input: IssueCreateInput!) { issueCreate(input: $input) { success } }',
    { input: { id: report.id, teamId: home.id, title: titleOf(report, signature), description: body, labelIds: labels ? labels.issueLabels.nodes.map((one) => one.id) : [] } })
  if (!issueCreate.success) throw new Error('linear refused')
  return 'filed'
}
