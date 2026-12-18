"""Weekly HTTPS check for reviewed, catalog entries. No cookies or redirects."""
import concurrent.futures
import csv
import json
import os
from collections import Counter
import urllib.request
import ipaddress
import re
import socket
import subprocess
from pathlib import Path

source = Path('index.html').read_text().split('const services = [',1)[1].split('].map',1)[0]
paths = re.findall(r'''^\s*\[["'][^"'\n]+["'],\s*["']([^"']+)''',source,re.M)
assert len(paths)==len(set(paths)) and len(paths)>=1000

def classify(status):
    if status.startswith('2'):
        return 'Успешный ответ'
    if status.startswith('3'):
        return 'Перенаправление не проверено'
    if status in ('404','410'):
        return 'Страница не найдена'
    if status.startswith('5'):
        return 'Сбой сервера'
    if status in ('401','403','418','429','451'):
        return 'Запрос ограничен'
    if status == 'network error':
        return 'Ошибка сети'
    if status == 'skipped':
        return 'Проверка пропущена'
    return 'Другой ответ HTTP'

def check(path):
    assert re.fullmatch(r'[a-z0-9][a-z0-9.-]+[.][a-z]{2,24}(/[a-z0-9./-]*)?',path)
    host = path.split('/')[0]
    try:
        addr = socket.gethostbyname(host)
        if not ipaddress.ip_address(addr).is_global:
            return path,'skipped',''
        def request(head):
            command = ['curl','-q','--silent','--max-time','14','--resolve',f'{host}:443:{addr}',
                       '--proto','=https','-o','/dev/null','-w','%{http_code}']
            # No redirects or cookies. Bound downloads on servers rejecting HEAD.
            command += ['--head'] if head else ['--max-filesize','1048576']
            try:
                result = subprocess.run(command+['https://'+path],capture_output=True,text=True,timeout=17)
            except (OSError,subprocess.TimeoutExpired):
                return 'network error'
            if result.returncode not in (0,63) or not re.fullmatch('[1-5][0-9]{2}',result.stdout):
                return 'network error'
            return result.stdout
        status=request(True)
        fallback=request(False) if status in ('400','403','404','405','406','410','418','500','501','502','504','network error') else ''
        return path,status,fallback
    except (OSError,subprocess.TimeoutExpired):
        return path,'network error',''

if __name__=='__main__':
    config=Path("config.js").read_text()
    api=re.search(r'SUPABASE_URL: "([^"]+)"',config)[1]
    key=re.search(r'SUPABASE_ANON_KEY: "(sb_publishable_[^"]+)"',config)[1]
    assert api=="https://hsebrtllstatcztmdpxe.supabase.co"
    try:
        req=urllib.request.Request(api+"/rest/v1/rpc/store_studio",data=b'{"task":"feed"}',
            headers={"apikey":key,"Content-Type":"application/json"})
        with urllib.request.urlopen(req,timeout=20) as res:
            for row in json.load(res):
                p=row.get('path','')
                if not re.fullmatch(r'[a-z0-9][a-z0-9.-]+[.][a-z]{2,24}(/[a-z0-9./-]*)?',p) or len(p)>120:
                    continue
                if row.get('hidden') and p in paths:paths.remove(p)
                elif not row.get('hidden') and p not in paths:paths.append(p)
    except (OSError,ValueError):
        print('::warning::Live feed unavailable, checking bundled entries only')
    counts=Counter()
    missing=[]
    with concurrent.futures.ThreadPoolExecutor(6) as pool,open('links.csv','w',newline='') as f:
        out=csv.writer(f)
        out.writerow(['service','HTTP HEAD','HTTP GET','final status','classification'])
        for path,head,get in pool.map(check,paths):
            status=get or head
            counts[status]+=1
            if status in ('404','410'):
                missing.append(path)
            out.writerow([path,head,get,status,classify(status)])
            if get:
                print(f"{path} HEAD {head} -> GET {get}")
            if not status.startswith('2'):
                print(path,status)

    if missing:
        print(f'::warning::{len(missing)} pages returned HTTP 404 or 410. Review links.csv')
    if os.getenv('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'],'a') as summary:
            print(f'### VEYLO · {sum(counts.values())} адресов',file=summary)
            print('Проверка из GitHub Actions. Доступность из России оценивается отдельно.\n',file=summary)
            print('| Ответ | Результат | Количество |\n|---|---|---:|',file=summary)
            for status,n in sorted(counts.items()):
                print(f'| {status} | {classify(status)} | {n} |',file=summary)
            if missing:
                print('\n**Проверить вручную (404 или 410)**\n',file=summary)
                for path in missing:
                    print(f'- `{path}`',file=summary)
