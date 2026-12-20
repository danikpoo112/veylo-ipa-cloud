"""Offline publication checks. Do not fetch or contact catalog sites."""
import json
from pathlib import Path
import re
from urllib.parse import urlparse
import xml.etree.ElementTree as ET

source = Path('index.html').read_text()
rows = json.JSONDecoder().raw_decode(source.split('const services = ', 1)[1])[0]
paths = {row[1] for row in rows}
assert len(rows) == len(paths) == len({row[3] for row in rows}) == 1001
assert all(re.fullmatch(r'[a-z0-9./-]+', path) and '..' not in path for path in paths)
ids = re.findall(r'\bid="([^"]+)"', source)
assert len(ids) == len(set(ids))
assert not re.search(r'sb_secret_|service_role|BEGIN PRIVATE KEY', source)
files = {'directory/' + p.replace('/', '_') + '.html' for p in paths}
files.add('directory/index.html')
root = 'https://danikpoo112.github.io/veylo-ipa-cloud/'
urls = [e.text for e in ET.parse('sitemap.xml').iterfind('.//{*}loc')]
assert len(urls) == 1003 and set(urls) == {root} | {root + p for p in files}
for filename in files:
    doc = Path(filename).read_text()
    schema = json.loads(re.search(r'ld\+json">(.*?)</script>', doc)[1])
    assert schema['url'] == root + filename and schema['description']
    assert 'property="og:image"' in doc and 'rel="canonical"' in doc
    for target in re.findall(r'href="([^"]+)"', doc):
        if not target.startswith(('https://','../')):
            assert (Path('directory') / target).is_file(), (filename,target)
for entry in json.loads(Path('news.json').read_text()):
    assert entry['app'] == 'veylo' or entry['app'] in paths and urlparse(entry['url']).scheme == 'https'
print('PASS: 1001 unique services, descriptions, metadata, local links, news and sitemap')

audit = json.loads(Path('audit5.json').read_text())
assert set(audit['results']) == paths - {'apteka-april.ru'}
accepted = [p for p,(code,state) in audit['results'].items() if state == 'response']
assert all(200 <= audit['results'][p][0] < 300 for p in accepted)
print(f"HTTP snapshot {audit['date']} · content {len(accepted)}, uncertain {len(audit.get('results'))-len(accepted)}")
