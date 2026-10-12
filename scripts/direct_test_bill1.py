import base64
import json
import urllib.request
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
parts = [
    {'text': 'Extract invoice details as JSON with keys: supplier_name, invoice_no, invoice_date, subtotal, vat, grand_total, items (list of {name, qty, unit, list_price, discounts, net_unit_price, amount})'},
    {'inline_data': {'mime_type': 'image/jpeg', 'data': base64.b64encode(content).decode('ascii')}}
]
payload = {
    'contents': [{'parts': parts}],
    'generationConfig': {'temperature': 0, 'maxOutputTokens': 8192, 'response_mime_type': 'application/json'}
}

model = 'models/gemini-2.5-flash'
url = f'https://generativelanguage.googleapis.com/v1beta/{model}:generateContent?key={api_key}'
print(f'Sending request to {model}...')
try:
    req = urllib.request.Request(url, data=json.dumps(payload).encode(), headers={'Content-Type': 'application/json'})
    with urllib.request.urlopen(req, timeout=30) as resp:
        res = json.load(resp)
        print('Response keys:', res.keys())
        cand = res.get('candidates', [{}])[0]
        print('finishReason:', cand.get('finishReason'))
        text = ''.join(p.get('text', '') for p in cand.get('content', {}).get('parts', []) if not p.get('thought'))
        print('Text length:', len(text))
        print('Extracted text:')
        print(text)
except urllib.error.HTTPError as e:
    print('HTTPError:', e.code, e.reason)
    print(e.read().decode())
except Exception as e:
    print('Exception:', type(e), e)

