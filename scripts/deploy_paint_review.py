"""Exact-baseline deployment of photo-first S-Link/Telegram paint review."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import urllib.request
import urllib.error
import uuid


def main():
    root=Path('/opt/smartpos_ai');stage=Path(__file__).resolve().parent
    expected=json.loads((stage/'expected.json').read_text())
    def verify_sources():
        for rel,digest in expected.items():
            p=root/rel
            actual=hashlib.sha256(p.read_bytes()).hexdigest() if p.exists() else None
            if actual!=digest:raise ValueError('Live source changed: '+rel)
    verify_sources()
    for rel in expected:compile((stage/rel).read_text(encoding='utf-8-sig'),rel,'exec')
    # Package initialization still imports the old processor, so test fixtures load
    # only the isolated new modules. No production AI/Telegram/SQL is contacted.
    env=dict(os.environ,PAINT_REVIEW_ROOT=str(stage/'paint_engine'),PYTHONDONTWRITEBYTECODE='1')
    subprocess.run([sys.executable,'-B',str(stage/'paint_review_test.py')],env=env,check=True)
    backup=root/'backups/2026-10-20'/('paint_review_'+uuid.uuid4().hex[:8])
    backup.mkdir(parents=True,mode=0o700)
    for rel,digest in expected.items():
        if digest:
            p=backup/rel;p.parent.mkdir(parents=True,exist_ok=True)
            shutil.copy2(root/rel,p)
    services=['smartpos-face-recognition','smartpos-telegram-ai']
    changed=[]
    try:
        subprocess.run(['systemctl','stop',*services],check=True)
        verify_sources()
        if (root/'paint_drafts.json').exists():shutil.copy2(root/'paint_drafts.json',backup/'paint_drafts.json')
        for rel in expected:
            p=root/rel;temp=p.with_name(p.name+'.paint-new')
            source=(stage/rel).read_text(encoding='utf-8-sig')
            temp.write_text(source,encoding='utf-8',newline='\n')
            os.chmod(temp,p.stat().st_mode if p.exists() else 0o644)
            os.replace(temp,p);changed.append(rel)
        subprocess.run(['systemctl','start',*services],check=True)
        for _ in range(20):
            try:
                urllib.request.urlopen('http://127.0.0.1:8000/api/v1/paint/status/__deployment_check__',timeout=2)
                raise ValueError('Unexpected deployment check draft')
            except urllib.error.HTTPError as exc:
                if exc.code==404:break
                raise
            except urllib.error.URLError:time.sleep(1)
        else:raise ValueError('API failed to become ready')
        for service in services:subprocess.run(['systemctl','is-active','--quiet',service],check=True)
    except BaseException:
        subprocess.run(['systemctl','stop',*services],check=False)
        for rel in reversed(changed):
            if expected[rel]:shutil.copy2(backup/rel,root/rel)
            else:(root/rel).unlink(missing_ok=True)
        subprocess.run(['systemctl','start',*services],check=True)
        raise
    print('BACKUP='+str(backup))
    print('Paint review deployed; both services active; status API healthy. No live photos/messages/products created.')


if __name__=='__main__':main()
