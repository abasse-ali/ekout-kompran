"""NVIDIA's API as it may answer on a bad day: a model withdrawn, a second one busy, then an option refused."""
import http.server, json, os, sys, time

ULTRA = 'nvidia/nemotron-3-ultra-550b-a55b'
SUPER = 'nvidia/nemotron-3.5-super-vl-120b-a12b'
calls = {}
SUMMARY = """## L'essentiel
Le **budget de l'été** est validé à douze mille euros, contre dix mille au départ.

## Décisions
- Budget validé à 12 000 €.
- Les affiches sont commandées vendredi, pour une livraison le 15.

## À faire
| Qui | Quoi | Quand |
|---|---|---|
| Camille | Planning des vacances | la semaine prochaine |
| Intervenant 2 | Compte rendu | ce soir |
"""

class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass
    def answer(self, code, body, kind='application/json'):
        data = body.encode()
        self.send_response(code)
        self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def do_GET(self):
        print('GET', self.path, flush=True)
        if self.path.endswith('guide.json'):
            guide = json.load(open('EkoutKompran/AI/guide.json', encoding='utf-8'))
            guide['ideas'].insert(0, {'title': 'Arrivée à distance', 'icon': 'antenna.radiowaves.left.and.right', 'question': 'Prêt pour une consigne reçue ?'})
            guide['summary'] += ' CONSIGNE-RECUE'
            return self.answer(200, json.dumps(guide))
        ids = ['google/gemma-3-12b-it', 'minimaxai/minimax-m3.1-flash', 'nvidia/nv-embed-v1', ULTRA, SUPER, 'nvidia/nemotron-3.5-lightning-30b-a3b']
        self.answer(200, json.dumps({'data': [{'id': i} for i in ids]}))
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        model = body['model']
        calls[model] = n = calls.get(model, 0) + 1
        said = body['messages'][-1]['content']
        if 'CONSIGNE-RECUE' in said: print('la consigne reçue à distance est utilisée', flush=True)
        print('POST', model, 'appel', n, 'option', 'chat_template_kwargs' in body, 'max', body['max_tokens'], 'texte', len(said), flush=True)
        # Once, the key is refused: the app must offer to ask again.
        if 'en panne' in said and not calls.get('panne'):
            calls['panne'] = 1
            return self.answer(401, json.dumps({'detail': 'Authentication failed'}))
        if model == ULTRA and os.environ.get('WITHDRAWN') == 'degraded':
            return self.answer(400, json.dumps({'status': 400, 'title': 'Bad Request', 'detail': "Function id 'x': DEGRADED function cannot be invoked"}))
        if model == ULTRA:
            return self.answer(410, json.dumps({'title': 'Gone', 'detail': 'The model has reached its end of life.'}))
        if model == SUPER and n == 1:
            return self.answer(503, json.dumps({'detail': 'ResourceExhausted: worker local total request limit reached'}))
        if 'chat_template_kwargs' in body:
            return self.answer(400, json.dumps({'error': {'message': 'Unsupported parameter: chat_template_kwargs'}}))
        text = 'Prêt !' if 'Prêt' in said else SUMMARY if len(said) > 400 else 'Budget de l\'été validé'
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream')
        self.send_header('Connection', 'close')
        self.end_headers()
        slow = 'compte rendu structuré' in said
        for i in range(0, len(text), 24):
            chunk = {'choices': [{'delta': {'content': text[i:i + 24]}, 'finish_reason': None}]}
            self.wfile.write(f'data: {json.dumps(chunk)}\n\n'.encode()); self.wfile.flush(); time.sleep(1.0 if slow else 0.08)
        self.wfile.write(b'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n')
        self.close_connection = True

http.server.ThreadingHTTPServer(('127.0.0.1', 8099), Handler).serve_forever()
