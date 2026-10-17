"""Invoice-specific vision request: complete JSON, current images only."""
import base64
import json
import sys
import time
import urllib.request
from pathlib import Path

def call_vision(paths,prompt,is_json=True,api_key=None,models=None):
    api_keys = []
    if api_key:
        api_keys = [api_key] if isinstance(api_key, str) else list(api_key)
    else:
        for name in ('__main__','telegram_ai_bot'):
            module=sys.modules.get(name)
            if module and hasattr(module,'GEMINI_API_KEYS'):
                api_keys=list(module.GEMINI_API_KEYS)
                models=models or getattr(module,'GEMINI_MODELS_HIERARCHY',None)
                break
            elif module and hasattr(module,'GEMINI_API_KEY'):
                api_keys=[module.GEMINI_API_KEY]
                if hasattr(module,'GEMINI_API_KEY_BACKUP') and module.GEMINI_API_KEY_BACKUP:
                    api_keys.append(module.GEMINI_API_KEY_BACKUP)
                models=models or getattr(module,'GEMINI_MODELS_HIERARCHY',None)
                break
        if not api_keys:
            for env_path in ('/opt/smartpos_ai/.env', 'c:/pos_desktop/.env'):
                if Path(env_path).exists():
                    for line in Path(env_path).read_text(encoding='utf-8').splitlines():
                        line=line.strip()
                        if line.startswith('GEMINI_API_KEY=') or line.startswith('GEMINI_API_KEY_BACKUP='):
                            val=line.split('=',1)[1].strip()
                            if val and val not in api_keys: api_keys.append(val)
    if not api_keys: raise ValueError('ยังไม่ได้ตั้งค่า Gemini Vision')
    parts=[{'text':prompt}]
    for path in paths:
        content=Path(path).read_bytes()
        parts.append({'inline_data':{'mime_type':'image/png' if str(path).lower().endswith('.png') else 'image/jpeg',
                                     'data':base64.b64encode(content).decode('ascii')}})
    payload={'contents':[{'parts':parts}],'generationConfig':{
        'temperature':0,'maxOutputTokens':16384,'response_mime_type':'application/json'}}
    model_list = models or [
        "models/gemini-3.6-flash",
        "models/gemini-3.5-flash",
        "models/gemini-flash-latest",
        "models/gemini-3.7-flash",
        "models/gemini-3.8-flash",
        "models/gemini-3.1-pro-preview",
        "models/gemini-pro-latest"
    ]
    deadline = time.monotonic() + 120
    for model in model_list:
        for key in api_keys:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise ValueError('อ่านภาพเกินเวลาที่กำหนด กรุณาลองใหม่ รูปเดิมยังอยู่ในงานค้าง')
            endpoint='https://generativelanguage.googleapis.com/v1beta/'+model+':generateContent?key='+key
            try:
                request=urllib.request.Request(endpoint,data=json.dumps(payload).encode(),headers={'Content-Type':'application/json'})
                with urllib.request.urlopen(request,timeout=min(30, remaining)) as response:data=json.load(response)
                candidate=data.get('candidates',[{}])[0]
                if candidate.get('finishReason')!='STOP':continue
                text=''.join(p.get('text','') for p in candidate.get('content',{}).get('parts',[]) if not p.get('thought'))
                parsed=json.loads(text)
                if isinstance(parsed,dict) and isinstance(parsed.get('items'),list):return text
            except Exception:
                # Do not log URLs containing API credentials, or accept partial JSON.
                time.sleep(min(1.5, max(0, deadline - time.monotonic())))
                continue
    raise ValueError('ตัวอ่านภาพไม่สามารถส่งข้อมูลครบได้ กรุณาลองใหม่ ไม่ได้ใช้ข้อมูลจากบิลเก่า')

