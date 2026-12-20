"""Public catalog smoke test. Never add candidates without visual review."""
import asyncio, json, io, re, sys, hashlib
from pathlib import Path
from PIL import Image
from playwright.async_api import async_playwright

source=Path('index.html').read_text()
apps=json.JSONDecoder().raw_decode(source.split('const services = ')[1])[0]
existing=set(json.loads(re.search(r'const previews=new Set\((\[.*?\])\);',source)[1]))|set(json.loads(re.search(r'const shotPacks=(\{.*?\});',source)[1]))
out=Path('review');out.mkdir(exist_ok=True)
part=int(sys.argv[1]) if len(sys.argv)>1 else 0
count=int(sys.argv[2]) if len(sys.argv)>2 else 1
rows={}
block=re.compile(r'captcha|verification required|access denied|проверка браузера|не робот|just a moment|403 forbidden|checking your browser|enable cookies|подтвердите, что вы|verify you are|blocked request|доступ ограничен|страница не найдена',re.I)

async def check(browser,path,gate):
 async with gate:
  assert re.fullmatch(r'[a-z0-9.-]+\.[a-z]+(?:/[a-z0-9./-]*)?',path)
  page=await browser.new_page(viewport={'width':390,'height':750},locale='ru-RU',is_mobile=True,has_touch=True,accept_downloads=False,service_workers='block')
  row=rows[path]={'http':None,'state':'unknown'}
  try:
   resp=await page.goto('https://'+path,wait_until='domcontentloaded',timeout=13000)
   if not resp:return
   row['http']=resp.status
   if not resp.ok:
    row['state']='review' if resp.status in (404,410) else 'inconclusive'
    return
   await page.wait_for_timeout(1450)
   txt=await page.locator('body').inner_text(timeout=2500)
   if block.search((await page.title())+' '+txt[:450]):row['state']='challenge';return
   if len(txt.strip())<28:row['state']='sparse';return
   row['state']='response'
   if path in existing:return
   im=Image.open(io.BytesIO(await page.screenshot(timeout=3500)))
   buf=io.BytesIO();im.save(buf,format='WEBP',quality=74)
   if not 3300<len(buf.getvalue())<152000:return
   file=hashlib.sha256(path.encode()).hexdigest()[:16]+'.webp'
   (out/file).write_bytes(buf.getvalue());row['candidate']=file
  except Exception as e:row['state']=type(e).__name__
  finally:await page.context.close()

async def main():
 async with async_playwright() as pw:
  b=await pw.chromium.launch()
  gate=asyncio.Semaphore(4)
  try:
   await asyncio.gather(*(check(b,r[1],gate) for r in apps[part::count]))
  finally:
   (out/f'part{part}.json').write_text(json.dumps(rows,sort_keys=True))
   await b.close()
asyncio.run(main())
