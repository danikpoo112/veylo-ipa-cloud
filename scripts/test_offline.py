"""Serve the public store locally. Exercise real service worker requests without external access."""
import os
import threading
from http.server import SimpleHTTPRequestHandler,ThreadingHTTPServer
from playwright.sync_api import sync_playwright,expect


class Local(SimpleHTTPRequestHandler):
    def log_message(self,*args):
        pass


with ThreadingHTTPServer(('127.0.0.1',0),Local) as server,sync_playwright() as pw:
    threading.Thread(target=server.serve_forever,daemon=True).start()
    root=f'http://127.0.0.1:{server.server_port}/'
    browser=pw.chromium.launch(executable_path=os.getenv('CHROMIUM_PATH'))
    ctx=browser.new_context(viewport={'width':390,'height':844})
    ctx.route('**/*',lambda r:r.continue_() if r.request.url.startswith(root) else r.abort())
    page=ctx.new_page()
    page.set_default_timeout(10000)
    page.goto(root)
    page.wait_for_function('navigator.serviceWorker.controller || navigator.serviceWorker.getRegistration().then(r=>Boolean(r?.active))')
    page.wait_for_function('!!navigator.serviceWorker.controller')
    page.goto(root+'?app=www.engadget.com')
    expect(page.locator('.preview img')).to_be_visible()
    page.wait_for_function("document.querySelector('.preview img')?.naturalWidth>0")
    page.evaluate("fetch('./config.js?code=private-test')")
    ctx.set_offline(True)
    page.goto(root+'?app=www.engadget.com')
    expect(page.locator('#networkHint')).to_be_visible()
    page.locator('#detailContent [data-save]').first.click()
    page.keyboard.press('Escape')
    page.click('[data-tab=saved]')
    page.once('dialog',lambda dialog:dialog.accept())
    page.click('#saveCopy5')
    expect(page.locator('#copyNote5')).to_contain_text('Карточек в копии')
    page.goto(root+'#saved')
    page.click('[data-tab=saved]')
    page.click('#openCopy5')
    expect(page.locator('#publicItems [data-app="www.engadget.com"]')).to_be_visible()
    page.keyboard.press('Escape')
    page.click('#clearCopy5')
    expect(page.locator('#openCopy5')).to_be_hidden()
    page.goto(root+'?app=www.engadget.com')
    page.wait_for_function("document.querySelector('.preview img')?.naturalWidth>0")
    page.keyboard.press('Escape')
    page.fill('#search','сжать фото')
    expect(page.locator('.info[data-app="squoosh.app"]')).to_be_visible()
    page.goto(root+'?list=vuejs.org,react.dev')
    expect(page.locator('#publicItems button')).to_have_count(2)
    page.goto(root+'#news')
    expect(page.locator('#newsItems .story').first).to_be_visible()
    page.goto(root+'#news/alternatives')
    page.reload()
    expect(page.locator('#newsItems .story')).to_have_count(1)
    expect(page.locator('#newsItems .story h2')).to_contain_text('Чем заменить')
    for route,selector in [('#saved','[data-tab=saved][aria-pressed=true]'), ('#find','#goalForm')]:
        page.goto(root+route)
        expect(page.locator(selector)).to_be_visible()
    urls=page.evaluate("""async()=>{const out=[];for(const key of await caches.keys()){
      const c=await caches.open(key);for(const r of await c.keys())out.push(r.url)
    }return out}""")
    assert urls and all(url.startswith(root) and '?' not in url and 'config.js' not in url for url in urls),urls
    browser.close()
    server.shutdown()
    print('PASS: offline search, card, preview, shared collection and public-only cache')
