"""Read supplied test images with the configured vision client; no PO/SQL writes."""
import ast
import base64
import json
import logging
import os
import pathlib
import time
import urllib.request
import importlib.util
from concurrent.futures import ThreadPoolExecutor

def main():
    root=pathlib.Path('/tmp/jenny_dynamic_20260909')
    env={}
    for line in pathlib.Path('/opt/smartpos_ai/.env').read_text().splitlines():
        if line.strip() and not line.strip().startswith('#') and '=' in line:
            key,value=line.split('=',1);env[key.strip()]=value.strip()
    scope=dict(os=os,json=json,base64=base64,urllib=urllib,time=time,
               logger=logging.getLogger('image-test'),GEMINI_API_KEY=env.get('GEMINI_API_KEY',''))
    tree=ast.parse(pathlib.Path('/opt/smartpos_ai/telegram_ai_bot.py').read_text())
    for node in tree.body:
        if isinstance(node,ast.Assign) and any(isinstance(t,ast.Name) and t.id=='GEMINI_MODELS_HIERARCHY' for t in node.targets):
            exec(compile(ast.Module(body=[node],type_ignores=[]),'<models>','exec'),scope)
        if isinstance(node,ast.FunctionDef) and node.name=='call_gemini_vision':
            exec(compile(ast.Module(body=[node],type_ignores=[]),'<vision-client>','exec'),scope)
    for node in ast.parse((root/'vision_parser.py').read_text()).body:
        if isinstance(node,ast.Assign) and any(isinstance(t,ast.Name) and t.id=='PROMPT' for t in node.targets):
            prompt=ast.literal_eval(node.value);break
    client_spec=importlib.util.spec_from_file_location('vision_client',root/'vision_client.py')
    client=importlib.util.module_from_spec(client_spec);client_spec.loader.exec_module(client)
    def read(n):
        if (root/f'bill{n}.json').exists():return
        text=client.call_vision([str(root/f'bill{n}.jpg')],prompt,is_json=True,
            api_key=scope['GEMINI_API_KEY'],models=scope['GEMINI_MODELS_HIERARCHY'])
        if text:
            data=json.loads(text)
            (root/f'bill{n}.json').write_text(json.dumps(data,ensure_ascii=False,indent=2))
            print(json.dumps({'bill':n,'data':data},ensure_ascii=False),flush=True)
        else:print(f'FAILED bill {n}',flush=True)
    with ThreadPoolExecutor(max_workers=2) as pool:list(pool.map(read,[1,2,3,4]))

if __name__=='__main__':main()

