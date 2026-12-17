"""Weekly HTTPS check for reviewed, static catalog entries. No cookies or redirects."""
import concurrent.futures
import csv
import ipaddress
import re
import socket
import subprocess
from pathlib import Path

source = Path('index.html').read_text().split('const services = [',1)[1].split('].map',1)[0]
paths = re.findall(r'''^\s*\[["'][^"'\n]+["'],\s*["']([^"']+)''',source,re.M)
assert len(paths)==len(set(paths)) and len(paths)>=200

def check(path):
    assert re.fullmatch(r'[a-z0-9][a-z0-9.-]+[.][a-z]{2,24}(/[a-z0-9./-]*)?',path)
    host = path.split('/')[0]
    try:
        addr = socket.gethostbyname(host)
        if not ipaddress.ip_address(addr).is_global:
            return path,'skipped'
        result = subprocess.run(['curl','-q','--silent','--max-time','14','--resolve',f'{host}:443:{addr}',
            '--proto','=https','--head','-o','/dev/null','-w','%{http_code}','https://'+path],
            capture_output=True,text=True,timeout=17)
        return path,result.stdout if not result.returncode else 'network error'
    except (OSError,subprocess.TimeoutExpired):
        return path,'network error'

if __name__=='__main__':
    with concurrent.futures.ThreadPoolExecutor(6) as pool,open('links.csv','w',newline='') as f:
        out=csv.writer(f)
        out.writerow(['service','HTTP HEAD'])
        for path,status in pool.map(check,paths):
            out.writerow([path,status])
            if not status.startswith('2'):
                print(path,status)
