"""Generate an isolated metadata overlay. No DNS, deployment or publishing."""
import argparse
from pathlib import Path
import xml.etree.ElementTree as ET

OLD = 'https://danikpoo112.github.io/veylo-ipa-cloud/'
NEW = 'https://veylo.ru/'

def prepare(destination=None):
    overlay = {}
    pages = [Path('index.html'), *sorted(Path('directory').glob('*.html'))]
    if len(pages) != 1003:
        raise ValueError('Incomplete directory')
    for page in pages:
        doc = page.read_text().replace(OLD, NEW)
        url = NEW + ('' if page.name == 'index.html' and page.parent == Path('.') else str(page))
        if doc.count('rel="canonical"') != 1 or f'rel="canonical" href="{url}"' not in doc:
            raise ValueError(str(page))
        overlay[page] = doc
    sitemap = Path('sitemap.xml').read_text().replace(OLD, NEW)
    urls = [n.text for n in ET.fromstring(sitemap).iterfind('.//{*}loc')]
    if len(urls) != 1003 or set(urls) != {NEW} | {NEW + str(p) for p in pages[1:]}:
        raise ValueError('Invalid sitemap')
    overlay[Path('sitemap.xml')] = sitemap
    overlay[Path('CNAME')] = 'veylo.ru\n'
    overlay[Path('robots.txt')] = 'User-agent: *\nAllow: /\nSitemap: ' + NEW + 'sitemap.xml\n'
    if destination:
        destination.mkdir(exist_ok=False)
        (destination / 'directory').mkdir()
        for path, content in overlay.items():
            (destination / path).write_text(content)
    print('PASS: 1003 canonical URLs and sitemap for veylo.ru', destination or '(dry run)')

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, help='New directory for changed files only')
    prepare(parser.parse_args().out)
