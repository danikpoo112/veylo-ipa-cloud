"""One pass over the reviewed Russian availability list. Python 3.10+."""
import ipaddress
import json
import os
from pathlib import Path
import re
import socket
import sys
import time
from urllib.request import build_opener, ProxyHandler, HTTPRedirectHandler, Request
from urllib.error import HTTPError, URLError

URL = 'https://hsebrtllstatcztmdpxe.supabase.co/functions/v1/veylo-notify/ru'


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


http = build_opener(ProxyHandler({}), NoRedirect())


def targets():
    html = (Path(__file__).resolve().parents[1] / 'index.html').read_text()
    read = lambda marker: json.JSONDecoder().raw_decode(html.split(marker, 1)[1])[0]
    paths = read('const publishedRussia=new Set(')
    catalog = {row[1] for row in read('const services = ')}
    if not paths or len(paths) != len(set(paths)) or any(
        p not in catalog or not re.fullmatch(r'[a-z0-9.-]+\.ru(?:/[a-z0-9/-]+)?|www\.pobeda\.aero|okko\.tv|(?:vk|lenta|www\.ixbt)\.com', p)
        for p in paths
    ):
        raise ValueError('Review the fixed list before enabling checks')
    return paths


def in_russia():
    with http.open('https://www.cloudflare.com/cdn-cgi/trace', timeout=10) as r:
        return b'loc=RU' in r.read(4096).splitlines()


def check(path):
    host = path.split('/')[0]
    try:
        if not all(ipaddress.ip_address(a[4][0]).is_global
                   for a in socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)):
            return None
        req = Request('https://' + path, headers={'User-Agent': 'VEYLO-Availability/1.0'})
        with http.open(req, timeout=8) as r:
            if r.status != 200 or r.headers.get_content_type() != 'text/html':
                return None
            body = r.read(8192).lower()
            if len(body) < 256 or any(k in body for k in (
                b'captcha', b'challenge-platform', b'access denied', b'just a moment',
                'доступ ограничен'.encode(), 'заблокирован'.encode())):
                return None
            return True
    except HTTPError as e:
        return False if e.code in (404, 410, 500, 502, 503, 504) else None
    except URLError as e:
        return False if isinstance(e.reason, (TimeoutError, ConnectionRefusedError)) else None
    except (TimeoutError, ConnectionRefusedError):
        return False
    except OSError:
        return None


def main():
    paths = targets()
    if sys.argv[1:] == ['--check-config']:
        print('Reviewed paths:', len(paths), 'No network requests.')
        return
    token = os.environ.get('VEYLO_RU_TOKEN', '')
    if sys.argv[1:] or os.environ.get('VEYLO_RU_CONFIRMED') != 'yes' or not re.fullmatch('[a-f0-9]{64}', token):
        sys.exit('Set VEYLO_RU_TOKEN and confirm a direct RU connection. See VEYLO_3.md.')
    if not in_russia():
        sys.exit('RU connection not confirmed')
    samples = {}
    for path in paths:
        result = check(path)
        if result is not None:
            samples[path] = result
        time.sleep(1)
    if sum(samples.values()) < 3 or not in_russia():
        sys.exit('Inconclusive run. No upload.')
    req = Request(URL, data=json.dumps(samples).encode(),
                  headers={'Content-Type': 'application/json', 'x-worker': token})
    with http.open(req, timeout=15) as response:
        if json.load(response).get('received') is not True:
            sys.exit('Upload not confirmed')
    print('Submitted:', len(samples), 'Available:', sum(samples.values()))


if __name__ == '__main__':
    main()
