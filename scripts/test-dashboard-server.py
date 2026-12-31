#!/usr/bin/env python3
"""Synthetic loopback dashboard for opt-in DashboardTransportTests. No real credentials or Hermes state."""
import argparse
import asyncio
import json
from aiohttp import web

parser = argparse.ArgumentParser()
parser.add_argument('--port', type=int, default=8670)
args = parser.parse_args()
app = web.Application()
leaks = 0

async def handle(request):
    global leaks
    path = request.path
    if path == '/leak':
        leaks += 1
        return web.json_response({'error': 'redirect reached'}, status=400)
    if path == '/audit':
        return web.json_response({'leaks': leaks})
    if path == '/app/pair/claim':
        body = await request.json()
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
        async for raw in ws:
            if raw.type == web.WSMsgType.BINARY:
                await ws.close(code=1003, message=b'Text JSON required')
                break
            if raw.type != web.WSMsgType.TEXT:
                continue
            message = json.loads(raw.data)
            method = message.get('method')
            if method == 'session.create':
                await ws.send_json({'id': message['id'], 'result': {'session_id': 'synthetic-session'}})
            elif method == 'prompt.submit':
                await ws.send_json({'params': {'type': 'approval.request', 'payload': {'command': 'synthetic setup', 'request_id': 'approval-1'}}})
            elif method == 'approval.respond':
                if message['params']['choice'] != 'once':
                    await ws.close()
                    break
                address = f'http://127.0.0.1:{args.port}'
                if mode == 'different':
                    address = f'http://127.0.0.1:{args.port + 1}'
                if mode == 'foreign':
                    address = 'https://hermes.example.com:8444'
                if mode == 'public':
                    address = 'http://example.com'
                await ws.send_json({'params': {'type': 'output', 'payload': {'text': f'Address: {address}\nCode: AB23-CD45\n'}}})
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
