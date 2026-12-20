"""Generate crawlable pages only from the public, fixed catalog. No account data."""
from pathlib import Path
import json,html,re,urllib.parse
source=Path('index.html').read_text()
def extract(marker):
 return json.JSONDecoder().raw_decode(source.split(marker,1)[1])[0]
rows=extract('const services = ')
notes=extract('const topicNotes=')
topics=extract('const cardTopics=')
base='https://danikpoo112.github.io/veylo-ipa-cloud/'
out=Path('directory');out.mkdir(exist_ok=True)
esc=html.escape
def slug(p):
 assert re.fullmatch(r'[a-z0-9./-]+',p) and '..' not in p
 return p.replace('/','_')+'.html'
assert len(rows)==len(set(slug(r[1]) for r in rows))==1000
def page(file,title,desc,body):
 u=base+'directory/'+file
 schema=json.dumps({"@context":"https://schema.org","@type":"CollectionPage" if file=="index.html" else "WebPage","name":title,"url":u,"description":desc,"inLanguage":"ru","isPartOf":{"@type":"WebSite","name":"VEYLO","url":base}},ensure_ascii=False).replace("<",r"\u003c")
 doc=f'''<!doctype html><html lang="ru"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{esc(title)} · VEYLO</title><link rel="canonical" href="{u}"><meta name="description" content="{esc(desc)}"><meta property="og:title" content="{esc(title)}"><meta property="og:description" content="{esc(desc)}"><meta property="og:url" content="{u}"><meta property="og:site_name" content="VEYLO"><meta property="og:type" content="website"><meta property="og:image" content="{base}veylo-512.png"><meta name="twitter:card" content="summary"><script type="application/ld+json">{schema}</script><link rel="stylesheet" href="page.css"><main><a href="../">◈ VEYLO</a>{body}</main></html>'''
 (out/file).write_text(doc)
def link(r):return f'<a href="{slug(r[1])}">{esc(r[0])}</a>'
alllinks=[]
for group in sorted({r[2] for r in rows}):
 alllinks.append('<h2>'+esc(group)+'</h2><nav>'+''.join(link(r) for r in rows if r[2]==group)+'</nav>')
page('index.html','Каталог веб-сервисов','Сервисы для работы, учёбы, отдыха и творчества по категориям.','<h1>Все сервисы</h1>'+''.join(alllinks))
urls=[base,base+'directory/index.html']
for row in rows:
 name,path,group,desc,_,_,_,i=row
 peers=[r for r in rows if r[7]==i and r[1]!=path]
 if not peers:peers=[r for r in rows if r[2]==group and r[1]!=path]
 more=''.join(link(r) for r in peers[:4])
 primary,limitation=notes[i]
 body=f'''<p><a href="index.html">Каталог</a> / {esc(group)} / {esc(topics[i][0])}</p>
 <h1>{esc(name)}</h1><p>{esc(desc)}</p><a class="open" href="../?app={urllib.parse.quote(path,safe='')}">Открыть карточку →</a>
 <h2>Когда пригодится</h2><p>{esc(primary)}</p><h2>Что учесть</h2><p>{esc(limitation)}</p>
 <p>Адрес сайта · <a href="https://{path}" rel="noreferrer">{esc(path)}</a></p>
 <h2>Смотрите также</h2><nav>{more}</nav>'''
 page(slug(path),name+' — '+topics[i][0],desc,body)
 urls.append(base+'directory/'+slug(path))
Path('sitemap.xml').write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'+''.join('<url><loc>'+u+'</loc></url>\n' for u in urls)+'</urlset>\n')
