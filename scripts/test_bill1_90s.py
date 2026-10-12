import base64
import json
import urllib.request
import time
from pathlib import Path

# Load env
api_key = None
with open('/opt/smartpos_ai/.env') as f:
    for line in f:
        if line.startswith('GEMINI_API_KEY='):
            api_key = line.split('=', 1)[1].strip()
            break

img_path = '/tmp/sahapleum_bill1.jpg'
content = Path(img_path).read_bytes()
import sys
sys.path.append('/opt/smartpos_ai')
from invoice_engine.parsers.vision_parser import PROMPT

parts = [
    {'text': PROMPT},
    {'inline_data': {'mime_type': 'image/jpeg', 'data': base64.b64encode(content).decode('ascii')}}
]
payload = {
    'contents': [{'parts': parts}],
    'generationConfig': {'temperature': 0, 'maxOutputTokens': 16384, 'response_mime_type': 'application/json'}
}

model = 'models/gemini-2.5-flash'
url = f'https://generativelanguage.googleapis.com/v1beta/{model}:generateContent?key={api_key}'
print(f'Sending request to {model} with timeout=90...')
t0 = time.time()
try:
    req = urllib.request.Request(url, data=json.dumps(payload).encode(), headers={'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=90) as resp:
        res = json.load(resp)
        elapsed = time.time() - t0
        print(f'Success in {elapsed:.1f}s!')
        cand = res.get('candidates', [{}])[0]
        print('finishReason:', cand.get('finishReason'))
        text = ''.join(p.get('text', '') for p in cand.get('content', {}).get('parts', []) if not p.get('thought'))
        print('Text length:', len(text))
        parsed = json.loads(text)
        print('Parsed successfully:')
        print(json.dumps(parsed, ensure_ascii=False, indent=2))
        with open('/tmp/bill1_parsed.json', 'w', encoding='utf-8') as f:
            json.dump(parsed, f, ensure_ascii=False, indent=2)
except urllib.error.HTTPError as e:
    print('HTTPError:', e.code, e.reason)
    print(e.read().decode())
except Exception as e:
    print('Exception:', type(e), e)

