#!/usr/bin/env python3
"""Synthetic loopback dashboard for opt-in DashboardTransportTests. No real credentials or Hermes state.

A path such as /gateway-two picks how Hermes asks for an approval, then what happens:
  gateway  Hermes's gateway behind the dashboard (1.1): events with a prompt_id. An app that sends an old request shape
           is taken for an old one, and gets requests that leave out a list of jobs, as the real relay does
  legacy   the dashboard's own chats (`dashboard.sessions: legacy`): JSON-RPC requests, withdrawn at once for an app that
           hasn't said it answers them. Fields it doesn't know are refused
  early    the same in 0.21.5, which doesn't name the machine or know a "not here" answer
  old      before 0.21.3: events with a request_id, or with none for /old-noid
Any other path is the gateway, with the address that path asks for.
"""
import argparse
import asyncio
import json
from aiohttp import web

parser = argparse.ArgumentParser()
parser.add_argument('--port', type=int, default=8670)
args = parser.parse_args()
app = web.Application()
leaks = 0
claims = 0
answers = {}  # mode -> what the app answered, for /answers/<mode>
WIRES = ('gateway', 'legacy', 'early', 'old')
BAIT = 'Address: http://127.0.0.1:9\nCode: BA2T-BA2T'


class Chat:
    """One socket's chat, speaking one wire."""

    def __init__(self, ws, wire, scenario, log, pairing):
        self.ws, self.wire, self.scenario, self.log, self.pairing = ws, wire, scenario, log, pairing
        self.old = self.answers_requests = self.prompted = False
        self.open = []  # names still waiting, oldest first

    async def output(self, text, session='synthetic-session', **args):
        await self.event('tool.complete', {'tool_id': 't', 'name': 'terminal', 'args': args,
                                           'result': {'output': text, 'exit_code': 0}}, session_id=session)

    async def finish(self):
        await self.output(self.pairing)

    async def event(self, kind, payload, **extra):
        await self.ws.send_json({'jsonrpc': '2.0', 'method': 'event', 'params': {
            'type': kind, 'session_id': 'synthetic-session', 'payload': payload, **extra}})

    async def request(self, rid, method, params, session='synthetic-session'):
        await self.ws.send_json({'jsonrpc': '2.0', 'id': rid, 'method': method,
                                 'params': {'session_id': session, **params}})

    async def ask(self, name, **extra):
        body = {'command': f'synthetic {name}', 'description': f'why {name}', 'runs_on': 'local', **extra}
        if self.wire == 'early':
            body.pop('runs_on')
        if self.wire != 'gateway':
            body['pattern_keys'] = ['recursive delete']
        self.open.append(name)
        if self.wire == 'gateway' and self.old:
            body.pop('jobs', None)
            await self.request(f'relay-prompt-{name}', 'approval', {'request_id': name, **body})
        elif self.wire == 'gateway':
            await self.event('approval.request', {'kind': 'approval', 'prompt_id': name, 'execution_generation': 7, **body})
        elif self.wire != 'old' and not self.answers_requests:
            self.open.remove(name)
            self.log.append({'withdrawn': name})
        elif self.wire != 'old':
            await self.request(f'srq-{name}', 'approval', {'request_id': name, **body})
        else:
            await self.event('approval.request', body if self.scenario == 'noid' else {'request_id': name, **body})

    async def settle(self, name):
        """Answered or timed out somewhere else."""
        self.open.remove(name)
        if self.wire == 'gateway':
            await self.event('approval.settled', {'prompt_id': name, 'execution_generation': 7})
        else:
            await self.event('request.cancel', {'id': f'srq-{name}', 'method': 'approval', 'reason': 'timeout'})

    async def submitted(self):
        if self.scenario == 'question':
            if self.wire != 'gateway':
                return await self.request('srq-q', 'clarify', {'question': 'Which one?', 'request_id': 'q'})
            return await self.event('clarify.request', {'prompt_id': 'q', 'execution_generation': 7, 'question': 'Which one?'})
        if self.scenario in ('connection', 'secret', 'sudo'):
            return await self.event(f'{self.scenario}.request', {'op_id': 'x'})
        if self.scenario == 'password':
            return await self.request('srq-sudo', 'sudo', {'command': 'true'})
        if self.scenario == 'gap':
            return await self.event('session.replay_gap', {'latest_seq': 9})
        if self.scenario == 'wait':
            return
        if self.scenario == 'unknown':
            await self.event('connection.request', {'op_id': 'x'}, session_id='someone-elses')
            await self.event('request.cancel', {'id': 'srq-gone', 'method': 'sudo', 'reason': 'timeout'})
            await self.request('srq-other', 'window.read', {}, session='someone-elses')
            await self.request('srq-window', 'window.read', {})
            if self.wire == 'early':  # nothing should come back
                await asyncio.sleep(0.5)
                await self.finish()
            return
        if self.scenario == 'remote':
            return await self.ask('one', runs_on='ssh')
        if self.scenario == 'bait':
            await self.output('nothing yet', command=BAIT)
            await self.output(BAIT, session='someone-elses')
            await self.output('Address: http://127.0.0.1:9')
            await self.event('message.delta', {'text': BAIT})
            return await self.ask('one', command=BAIT)
        if self.scenario == 'jobs':
            return await self.ask('jobs', jobs=[{'index': 1, 'name': 'a', 'summary': 'a'}, {'index': 2, 'name': 'b', 'summary': 'b'}])
        await self.ask('one')
        if self.scenario == 'two':
            await self.ask('two')
        if self.scenario == 'settled':
            await asyncio.sleep(0.5)
            await self.settle('one')
            await asyncio.sleep(0.5)
            await self.ask('two')

    async def answered(self, name, choice):
        self.log.append({name: choice})
        if name in self.open:
            self.open.remove(name)
        if self.scenario == 'remote':
            await self.event('message.complete', {'text': 'I was told no.'})
        elif not self.open:
            await self.finish()

    async def receive(self, message):
        method, rid, params = message.get('method'), message.get('id'), message.get('params') or {}

        async def reply(result=None, error=None):
            await self.ws.send_json({'jsonrpc': '2.0', 'id': rid,
                                     **({'error': {'code': error, 'message': 'refused'}} if error else {'result': result})})
        if method is None:  # the answer to a request
            if 'error' in message:
                self.log.append({rid: message['error']['code']})
                await self.finish()
            elif (name := rid.removeprefix('srq-').removeprefix('relay-prompt-')) in self.open:
                await self.answered(name, message['result']['choice'])
        elif method == 'client.capabilities':
            if self.wire == 'old':
                return await reply(error=-32601)
            self.answers_requests = params.get('server_requests') is True
            await reply({} if self.wire == 'early' else {'declines_not_shown': True})
        elif method == 'session.create':
            self.old = self.old or 'cols' in params
            await reply({'session_id': 'synthetic-session'})
        elif method == 'prompt.submit':
            self.old = self.old or not params.get('submission_id')
            if self.prompted:
                self.log.append('second prompt')
                return await reply(error=4009)
            self.prompted = True
            if self.wire != 'gateway' and set(params) - {'session_id', 'text'}:
                return await reply(error=4000)
            await reply({'status': 'streaming'})
            await self.submitted()
        elif method == 'approval.respond':
            if self.wire == 'gateway' and (params.get('execution_generation') != 7 or 'prompt_id' not in params):
                return await reply(error=4001)
            if self.scenario == 'refused' and not self.log:
                self.log.append('refused')
                return await reply(error=5004)
            name = params['prompt_id' if self.wire == 'gateway' else 'request_id']
            await reply({'resolved': 1})
            await self.answered(name, params['choice'])


async def handle(request):
    global leaks, claims
    path = request.path
    if path == '/leak':
        leaks += 1
        return web.json_response({'error': 'redirect reached'}, status=400)
    if path == '/audit':
        return web.json_response({'leaks': leaks, 'claims': claims})
    if path.startswith('/answers/'):
        return web.json_response(answers.get(path.split('/')[2], []))
    if path == '/app/pair/claim':
        claims += 1
        body = await request.json()
        if body.get('code') == 'SL2W-SL2W':
            await asyncio.sleep(1)
        if body.get('code') != 'AB23-CD45':
            return web.json_response({}, status=400)
        return web.json_response({'url': f'http://{request.host}',
                                  'bots': [{'profile': 'dashboard-fixture', 'key': 'synthetic'}]})
    if path.endswith('/v1/capabilities'):
        return web.json_response({})
    mode = path.split('/')[1]
    if path.endswith('/auth/password-login'):
        if mode == 'loginredirect':
            raise web.HTTPTemporaryRedirect(location=f'http://localhost:{args.port}/leak')
        body = await request.json()
        if body.get('username') != 'tester' or body.get('password') != 'synthetic':
            return web.json_response({}, status=401)
        response = web.json_response({})
        response.set_cookie('dashboard', 'synthetic-session', httponly=True)
        return response
    if request.cookies.get('dashboard') != 'synthetic-session':
        return web.json_response({}, status=401)
    if path.endswith('/api/auth/ws-ticket'):
        return web.json_response({'ticket': 'synthetic-ticket'})
    if path.endswith('/api/ws'):
        if mode == 'wsredirect':
            raise web.HTTPTemporaryRedirect(location=f'http://localhost:{args.port}/leak')
        if request.query.get('ticket') != 'synthetic-ticket':
            return web.json_response({}, status=403)
        ws = web.WebSocketResponse()
        await ws.prepare(request)
        if mode == 'closed':
            await ws.close()
            return ws
        wire, _, scenario = mode.partition('-')
        if wire not in WIRES:
            wire, scenario = 'gateway', 'ok'
        address = {'different': f'http://127.0.0.1:{args.port + 1}', 'foreign': 'https://hermes.example.com:8444',
                   'public': 'http://example.com'}.get(mode, f'http://127.0.0.1:{args.port}')
        log = answers[mode] = []
        chat = Chat(ws, wire, scenario, log,
                    f"Address: {address}\nCode: {'SL2W-SL2W' if mode == 'slowclaim' else 'AB23-CD45'}\n")
        asyncio.get_running_loop().call_later(10, lambda: asyncio.ensure_future(ws.close()))  # so a stuck test fails
        await chat.event('gateway.ready', {'session_authority': True} if wire == 'gateway' else {})
        async for raw in ws:
            if raw.type == web.WSMsgType.BINARY:
                await ws.close(code=1003, message=b'Text JSON required')
                break
            if raw.type != web.WSMsgType.TEXT:
                continue
            await chat.receive(json.loads(raw.data))
        if scenario == 'wait':
            log.append('closed')
        return ws
    return web.json_response({}, status=404)

app.router.add_route('*', '/{path:.*}', handle)
async def main():
    runner = web.AppRunner(app)
    await runner.setup()
    try:
        for port in (args.port, args.port + 1):
            await web.TCPSite(runner, '127.0.0.1', port).start()
        await asyncio.Event().wait()
    finally:
        await runner.cleanup()

asyncio.run(main())
