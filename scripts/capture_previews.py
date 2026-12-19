"""Generate candidates only. Inspect the screenshots before adding a pack."""
import json,io,base64,re
from pathlib import Path
from PIL import Image
from playwright.sync_api import sync_playwright
s=Path("index.html").read_text()
apps={a[1] for a in json.JSONDecoder().raw_decode(s.split("const services = ")[1])[0]}
existing=set(json.loads(re.search(r'const previews=new Set\((\[.*?\])\);',s)[1]))|set(json.loads(re.search(r'const shotPacks=(\{.*?\});',s)[1]))
choices='www.openstreetmap.org github.com www.geogebra.org/calculator www.remove.bg/ru www.culture.ru vkvideo.ru www.icloud.com gitlab.com www.ivi.ru www.perplexity.ai www.figma.com www.notion.com www.canva.com www.dropbox.com www.desmos.com/calculator www.windy.com www.khanacademy.org www.arduino.cc www.rust-lang.org www.wikipedia.org www.booking.com soundcloud.com www.reddit.com www.python.org www.duolingo.com ru.wikipedia.org gramota.ru stepik.org www.wolframalpha.com www.ozon.ru www.pexels.com www.britannica.com www.deepl.com www.photopea.com'.split()
out=Path('review');out.mkdir(exist_ok=True)
with sync_playwright() as pw:
 b=pw.chromium.launch()
 for path in choices:
  if path not in apps or path in existing:continue
  page=b.new_page(viewport={'width':390,'height':750},locale='ru-RU',is_mobile=True,has_touch=True,accept_downloads=False)
  try:
   response=page.goto('https://'+path,wait_until='domcontentloaded',timeout=11500)
   if not response or not response.ok:continue
   page.wait_for_timeout(1800)
   if re.search('captcha|verify you|access denied|проверка браузера|не робот|just a moment',page.title(),re.I):continue
   pic=Image.open(io.BytesIO(page.screenshot(timeout=3500)))
   buf=io.BytesIO();pic.save(buf,format='WEBP',quality=78)
   if len(buf.getvalue())<2600:continue
   (out/(path.replace('/','_')+'.json')).write_text(json.dumps({path:'data:image/webp;base64,'+base64.b64encode(buf.getvalue()).decode()}))
   print('Preview',path,flush=True)
  except Exception as exc:print(path,type(exc).__name__)
  finally:page.context.close()
 b.close()
