"""Offline catalog regressions. Requires Playwright and Chromium."""
import os
import re
import json
import base64
import struct
from pathlib import Path

from playwright.sync_api import expect, sync_playwright

HTML = Path("index.html").read_text()


def validate_previews():
    bundled = set(json.loads(re.search(r'const previews=new Set\((\[.*?\])\);', HTML)[1]))
    packs = json.loads(re.search(r'const shotPacks=(\{.*?\});', HTML)[1])
    services={row.split(',')[1].strip().strip(chr(34)+chr(39)) for row in HTML.split('const services = [',1)[1].split('].map',1)[0].splitlines() if row.lstrip().startswith('[')}
    assert (bundled | set(packs)).issubset(services)
    assert not bundled.intersection(packs)
    for service in bundled:
        assert Path('previews',service.replace('/','_')+'.webp').is_file()
    for name in set(packs.values()):
        data = json.loads(Path('previews',name+'.json').read_text())
        assert set(data)=={k for k,v in packs.items() if v==name}
        for image in data.values():
            prefix,encoded=image.split(',',1)
            assert prefix=='data:image/webp;base64'
            raw=base64.b64decode(encoded,validate=True)
            assert raw[:4]==b'RIFF' and raw[8:12]==b'WEBP'
            assert struct.unpack('<I',raw[4:8])[0]+8==len(raw)
    return len(bundled)+len(packs)


SHOTS=validate_previews()
URL = "https://catalog.test/veylo-ipa-cloud/"
SDK = """
const userSession = {user:{id:'test', email:'test@example.org'}};
window.leads={};window.saved = []; window.rows=[];

window.supabase = {createClient: () => ({
  auth: {
    signUp:async()=>({data:{session:null}}),
    signInWithPassword:async()=>({data:{session:userSession}}),
    getSession: () => ({data:{session:null}}),
    onAuthStateChange: callback => window.emitAuth = callback,
    resetPasswordForEmail: (email, options) => {
      window.redirect = options.redirectTo;
      return {};
    },
    signOut:async()=>({}),
    updateUser: ({password,data}) => {
      if(data)return {};
      saved.push(password);
      if (saved.length === 1) return {error: new Error('Rejected')};
      emitAuth('USER_UPDATED', userSession);
      return {};
    }
  },
  rpc:async (method,{op,item,val,msg,task,payload,body,device,kind,slot,source}={})=>{
    if(method==='store_metric5'){(window.stats5calls??=[]).push({device,kind,slot,source});return {data:true}}
    if(method==='store_sets4')return {data:[{paths:['vuejs.org','react.dev'],mine:false,cover:1}]};
    if(method==='store_settings4'){
      if(payload)window.personal4={rev:(window.personal4?.rev||0)+1,prefs:payload};
      return {data:window.personal4||{rev:0,prefs:null}};
    }
    if(method==='store_digest4')return {data:{days:[],releases:[{path:'vuejs.org',released:'2026-10-01T10:00:00Z',url:'https://github.com/vuejs/core/releases/tag/v3.0',version:'v3.0'}]}};
    if(method==='store_pulse')return {data:{day:'2026-12-19',leaders:[{path:'www.notion.com',hits:8}],month:[{path:'www.notion.com',hits:20}],rising:[{path:'squoosh.app',gain:4}],since:'2026-12-17',incidents:[]}};
    if(method==='store_plus'){
      if(op==='issues')return {data:{'www.wildberries.ru':2}};
      if(op==='clicks')return {data:{'lucide.dev':42}};
      if(op==='save')window.prefs=body;
      return {data:window.prefs||{}};
    }
    if(method==='store_studio'){
      if(task==='shelves')return {data:window.shelves||{}};
      if(task==='curate')window.shelves={[payload.slot]:payload.paths};
      if(task==='log')return {data:[{operation:'import',subject:'1',created:'2026-12-18',admin:'admin'}]};
      if(task==='backup')return {data:{overrides:[],shelves:{}}};
      if(task==='folders')return {data:window.testFolders||{version:0,items:[]}};
      if(task==='save_folders'){window.testFolders={items:payload.items,version:payload.version+1};return {data:window.testFolders}}
      if(task==='week')return {data:[{path:'lucide.dev',hits:5}]};
      if(task==='batch')window.batch=payload;
      if(task==='feed')return {data:window.demo?[window.demo]:[]};
      if(task==='one')return {data:window.demo||{}};
      if(task==='shot')return {data:window.demo?.shot};
      if(task==='save')window.demo={...payload,added:true,has_shot:!!payload.shot};
      if(task==='hide')window.demo.hidden=payload.hidden;
      if(task==='people')return {data:[{id:'sample',email:'tester@example.org',muted:false}]};
      if(task==='summary')return {data:{accounts:1}};
      return {data:true};
    }
    if(method==='store_discovery')return {data:{popular:['chatgpt.com'],scores:{'lucide.dev':[4.5,2]},rf:{'lucide.dev':[4,5],'cloud.mail.ru':[2,2]}}};
    if(op==='inbox')return {data:{requests:[{kind:'suggest',state:'new',note:'Service',email:'one@example.org',id:'a'},{kind:'partner',state:'processing',note:'Partner',email:'two@example.org',id:'b'}]}};
    if(op==='requests')return {data:{...window.leads}};
    if(op==='request'){window.leads[item]='new';window.requestNote=msg}
    if(op==='withdraw')delete window.leads[item];
    if(op==='comments')return {data:[{stars:4,note:'<img src=x>',submitted:'2026-12-15'}]};
    if(op==='mine')return {data:{report:window.vote??null,review:null}};
    if(op==='report')window.vote=val==='true';
    return {data:true};
  },
  from: table => ({
    select(){return this},
    eq(key,id){
      if(key==='user_id')this.id=id;
      if(key==='service_path')rows=rows.filter(r=>r.user_id!==this.id||r.service_path!==id);
      this.data=rows.filter(r=>r.user_id===this.id);
      return this
    },
    delete(){return this},
    upsert(list){rows.push(...list);return {}},
    maybeSingle(){return {data:window.isOwner?{role:'owner'}:null}},
  })
})};
"""


def load(page, sdk):
    def respond(route):
        url = route.request.url
        if url.endswith(('.webp','.json','.css')):
            route.fulfill(path=Path(url[len(URL):]))
            return
        if url.split('?')[0] == URL:
            route.fulfill(content_type="text/html", body=HTML)
        elif url == URL + "config.js":
            route.fulfill(content_type="text/javascript", body="window.VEYLO_CONFIG={SUPABASE_URL:'x',SUPABASE_ANON_KEY:'y'}")
        elif sdk and url.endswith("/supabase.min.js"):
            route.fulfill(content_type="text/javascript", body=SDK)
        else:
            route.abort()

    page.unroute("**/*")
    page.route("**/*", respond)
    page.goto(URL)
    page.click("#accountOpen")
    page.fill("#authEmail", "test@example.org")
    page.click("#forgotPassword")


def recovery(page):
    load(page, False)
    expect(page.locator("#authStatus")).to_contain_text("недоступен")
    load(page, True)
    assert page.evaluate("window.redirect") == URL
    page.click("[data-close=authModal]")
    page.evaluate("emitAuth('PASSWORD_RECOVERY', userSession)")
    page.fill("#newPassword", "example-password")
    page.fill("#confirmPassword", "wrong")
    page.click("#savePassword")
    expect(page.locator("#recoveryStatus")).to_contain_text("не совпадают")
    assert page.evaluate("saved") == []
    page.fill("#confirmPassword", "example-password")
    page.click("#savePassword")
    expect(page.locator("#recoveryStatus")).to_contain_text("Не удалось")
    page.click("#savePassword")
    expect(page.locator("#recoveryStatus")).to_contain_text("Пароль изменён")
    expect(page.locator("#recoveryForm")).to_be_hidden()
    assert page.evaluate("saved") == ["example-password"] * 2
    page.click("[data-close=authModal]")


def sync_bookmarks(page):
    page.evaluate("emitAuth('SIGNED_OUT',null)")
    page.click('[data-tab=catalog]')
    page.click('[data-save="web.telegram.org"]')
    page.evaluate("emitAuth('SIGNED_IN',userSession)")
    page.click('[data-tab=saved]')
    expect(page.locator('.info')).to_have_count(0)
    page.click('#accountOpen')
    page.fill('#profileName','Мой профиль')
    page.click('#profileSubmit')
    expect(page.locator('#profileStatus')).to_contain_text('сохранено')
    page.click('#importSaved')
    expect(page.locator('#profileCount')).to_contain_text('· 1')
    page.click('#changePassword')
    page.click('#cancelPassword')
    page.click('[data-close=authModal]')
    page.evaluate("emitAuth('SIGNED_IN',{user:{id:'other'}})")
    expect(page.locator('.info')).to_have_count(0)
    page.evaluate("emitAuth('SIGNED_IN',userSession)")
    expect(page.locator('.info')).to_have_count(1)
    page.click('.row [data-save]')
    expect(page.locator('.info')).to_have_count(0)
    page.click('#accountOpen')
    page.click('#signOut')
    expect(page.locator('.info')).to_have_count(1)
    page.click('.row [data-save]')


def community(page):
    load(page,True)
    page.click('[data-close=authModal]')
    page.click('#theme')
    expect(page.locator('html')).to_have_class('dark')
    page.click('#newLabel')
    expect(page.locator('#resultCount')).to_contain_text('894')
    expect(page.locator('.info')).to_have_count(48)
    expect(page.locator('.info').first).to_contain_text('Россельхозбанк')
    page.locator('#categories').get_by_text('Популярные').click()
    expect(page.locator('.info')).to_have_count(1)
    page.evaluate("emitAuth('SIGNED_IN',userSession)")
    expect(page.locator('#accountOpen')).to_have_text('Аккаунт')
    page.click('.info')
    expect(page.locator('[data-comments]')).to_contain_text('<img src=x>')
    expect(page.locator('[data-comments] img')).to_have_count(0)
    page.click('[data-vote=true]')
    expect(page.locator('[data-vote=true]')).to_have_attribute('aria-pressed','true')
    page.select_option('.review select','4')
    page.fill('.review textarea','Проверка')
    page.click('.review button')
    expect(page.locator('[data-feedback]')).to_contain_text('отправлен')
    page.keyboard.press('Escape')
    page.click('#premiumOpen')
    for kind in ['premium','partner','promote','placement']:
        page.select_option('#businessBody select',kind)
        if kind=='premium':page.click('.termChoice button:last-child')
        page.fill('#businessBody textarea','Описание')
        page.click('#businessBody form button')
        expect(page.locator('[data-withdraw='+kind+']')).to_be_visible()
        if kind=='premium':assert page.evaluate('requestNote')=='Период — Год. Описание'
    for kind in ['premium','partner','promote','placement']:
        page.click('[data-withdraw='+kind+']')
    expect(page.locator('[data-withdraw]')).to_have_count(0)
    page.keyboard.press('Escape')
    page.reload()
    expect(page.locator('html')).to_have_class('dark')
    expect(page.locator('#newLabel')).to_have_text('Новинки')

def studio(page):
    page.set_viewport_size({'width':375,'height':812})
    load(page,True)
    page.click('[data-close=authModal]')
    page.click('#galleryRail [data-app="www.wolframalpha.com"]')
    expect(page.locator('.preview img')).to_have_js_property('complete',True)
    assert page.locator('.preview img').evaluate('img=>img.naturalWidth>0')
    page.keyboard.press('Escape')
    page.click('[data-list="Топ недели"]')
    expect(page.locator('.info')).to_have_count(1)
    expect(page.locator('.info')).to_contain_text('1 · Lucide')
    page.locator('#categories').get_by_text('Выбор редакции',exact=True).click()
    expect(page.locator('.info')).to_have_count(10)
    page.click('[data-tab=search]')
    page.fill('#search','телегарм')
    expect(page.locator('.info')).to_contain_text('Telegram')
    page.fill('#search','')
    page.click('[data-tab=today]')
    page.click('#gallery [data-list]')
    expect(page.locator('#resultCount')).to_contain_text(str(SHOTS))
    page.click('[data-tab=today]')
    page.click('[data-list="Работает без VPN"]')
    service=page.locator('.info[data-app="lucide.dev"]')
    expect(service).to_contain_text('4 из 5')
    service.click()
    expect(page.locator('.preview')).to_be_visible()
    page.click('.preview')
    expect(page.locator('.preview.big')).to_be_visible()
    page.click('#expandShot')
    expect(page.locator('#viewer')).to_be_visible()
    expect(page.locator('#viewerName')).to_contain_text('Lucide')
    expect(page.locator('#viewerImage')).to_be_visible()
    page.keyboard.press('ArrowRight')
    expect(page.locator('#viewerName')).not_to_contain_text('Lucide')
    page.click('#viewerPrev')
    expect(page.locator('#viewerName')).to_contain_text('Lucide')
    page.keyboard.press('Escape')
    expect(page.locator('#viewer')).to_be_hidden()
    expect(page.locator('#detailModal')).to_be_visible()
    page.keyboard.press('Escape')
    page.locator('#categories').get_by_text('История',exact=True).click()
    expect(page.locator('.info').first).to_contain_text('Lucide')
    page.click('#clearHistory')
    expect(page.locator('.info')).to_have_count(0)
    page.evaluate("localStorage.setItem('veylo.history.test',JSON.stringify(['lucide.dev']))")
    page.locator('#options summary').click()
    page.uncheck('#tracking')
    page.evaluate("window.isOwner=true;emitAuth('SIGNED_IN',userSession)")
    page.click('#accountOpen')
    expect(page.locator('.info')).to_have_count(0)
    expect(page.locator('#collectionNote')).to_contain_text('отключена')
    page.click('#inbox')
    page.select_option('.queueFilters select','processing')
    expect(page.locator('[data-state]:visible')).to_have_count(1)
    page.fill('.queueFilters input','one')
    expect(page.locator('[data-state]:visible')).to_have_count(0)
    page.click('[data-close=businessModal]')
    if not page.locator('#studioOpen').is_visible():
        page.click('#accountOpen')
    page.click('#studioOpen')
    page.locator('.studioList input').first.check()
    page.once('dialog',lambda dialog:dialog.accept())
    page.locator('#bulk').get_by_text('Скрыть',exact=True).click()
    assert page.evaluate('window.batch.mode==="hide" && window.batch.paths.length===1')
    page.select_option('#entryFilter','shot')
    expect(page.locator('.studioList article')).to_have_count(20)
    expect(page.locator('#entryTotal')).to_contain_text(f'из {SHOTS}')
    page.select_option('#entryFilter','missing')
    expect(page.locator('#entryTotal')).to_contain_text(str(1001-SHOTS))
    page.get_by_role('searchbox',name='Найти в каталоге').fill('Telegram')
    page.locator('.studioList').get_by_text('Изменить',exact=True).first.click()
    page.click('#entryBack')
    expect(page.locator('#entryFilter')).to_have_value('missing')
    expect(page.get_by_role('searchbox',name='Найти в каталоге')).to_have_value('Telegram')
    page.select_option('#entryFilter','all')
    page.click('[data-pane=new]')
    page.fill('#entryForm [name=path]','https://example.org')
    page.fill('#entryForm [name=name]','Пример')
    page.fill('#entryForm [name=summary]','Описание')
    page.fill('#entryForm [name=category]','Тест')
    page.locator('.uploads input').first.set_input_files('veylo-192.png')
    expect(page.locator('.uploads img').first).to_be_visible()
    page.locator('.uploads input').last.set_input_files('veylo-192.png')
    expect(page.locator('.uploads img').last).to_be_visible()
    page.click('#draft summary')
    expect(page.locator('#draft')).to_contain_text('Пример')
    page.fill('[name=sponsor]','Проверка')
    page.fill('[name=start_date]','2027-01-03')
    page.fill('[name=until_date]','2027-01-01')
    page.click('#entryForm .btn')
    expect(page.locator('#entryForm [role=status]')).to_contain_text('позже')
    page.fill('[name=sponsor]','')
    page.click('#entryForm .btn')
    expect(page.locator('.studioList')).to_contain_text('Пример')
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
    page.once('dialog',lambda dialog:dialog.accept())
    page.get_by_text('Убрать',exact=True).click()
    expect(page.locator('.studioList')).to_contain_text('Скрыто')
    page.get_by_text('Вернуть',exact=True).click()
    expect(page.locator('.studioList')).not_to_contain_text('Скрыто')
    page.click('[data-pane=people]')
    expect(page.locator('#studioBody')).to_contain_text('tester@example.org')
    page.select_option('#peopleRole','muted')
    expect(page.locator('#peopleRole')).to_have_value('muted')
    page.click('[data-pane=summary]')
    expect(page.locator('#studioBody')).to_contain_text('Аккаунты')
    page.click('[data-pane=ads]')
    expect(page.locator('#studioBody select')).to_be_visible()
    page.keyboard.press('Escape')
    page.click('[data-tab=today]')
    page.locator('#galleryRail [data-app="example.org"]').scroll_into_view_if_needed()
    expect(page.locator('#galleryRail [data-app="example.org"] img')).to_have_attribute('src',re.compile('^data:image/'))
    page.click('#galleryRail [data-app="example.org"]')
    page.click('#expandShot')
    expect(page.locator('#viewerPrev')).to_be_disabled()
    page.click('#viewerNext')
    page.click('#viewerCard')
    expect(page.locator('#detailTitle')).to_contain_text('CSS Gradient')
    page.keyboard.press('Escape')
    page.click('#suggest')
    page.fill('#businessBody textarea','Сервис https://example.org')
    page.click('#businessBody form button')
    expect(page.locator('[data-withdraw=suggest]')).to_be_visible()

def motion_features(page):
    page.set_default_timeout(6000)
    page.set_viewport_size({'width':320,'height':750})
    page.emulate_media(reduced_motion='no-preference')
    load(page,False)
    page.click('[data-close=authModal]')
    plane=page.locator('#feature .plane')
    expect(plane).to_have_css('animation-name','vFlight')
    page.click('[data-tab=catalog]')
    expect(page.locator('#chapter .catalogArt')).to_be_visible()
    expect(page.locator('#chapter .faceLeaf')).to_have_css('animation-name','floatPage')
    assert page.locator('nav').evaluate("n=>n.style.getPropertyValue('--tab-x')")== '100%'
    page.click('#options summary')
    page.check('#calm')
    page.reload()
    expect(page.locator('#calm')).to_be_checked()
    expect(plane).to_have_css('animation-name','none')
    page.click('#options summary')
    page.uncheck('#calm')
    expect(plane).to_have_css('animation-name','vFlight')
    page.emulate_media(reduced_motion='reduce')
    expect(plane).to_have_css('animation-name','none')
    expect(page.locator('nav')).to_have_css('transition-duration','0s')
    page.click('[data-tab=saved]')
    expect(page.locator('#chapter .savedArt')).to_be_visible()
    expect(page.locator('#chapter .faceLeaf')).to_have_css('animation-name','none')
    page.click('#startShelf')
    expect(page.locator('#chapter .catalogArt')).to_be_visible()
    for width in (320,390,641,680,768,1280):
        page.set_viewport_size({'width':width,'height':750})
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        if width<=680:
            assert page.locator('.hero .search').bounding_box()['width']>width*.68
    assert page.evaluate("document.documentElement.scrollWidth===innerWidth")


def category_access(page):
    page.set_viewport_size({'width':320,'height':750})
    page.set_default_timeout(6500)
    page.add_init_script("Date.now=()=>Date.parse('2026-12-19T20:00:00+03:00')")
    load(page,True)
    page.click('[data-close=authModal]')
    page.click('[data-tab=catalog]')
    page.click('#sectionsOpen')
    groups=page.locator('#allSections [data-group]')
    expect(groups).to_have_count(33)
    assert sum(map(int,groups.locator('small').all_text_contents()))==1001
    page.fill('#findSection','Photopea')
    page.locator('#allSections button:visible').click()
    expect(page.locator('#topicLabel')).to_have_text('Фото')
    page.select_option('#topicPick','Обработка фото')
    expect(page.locator('.info[data-app="www.photopea.com"]')).to_be_visible()
    expect(page.locator('.info[data-app="squoosh.app"]')).to_have_count(0)
    page.click('[data-tab=today]')
    page.click('[data-list="Работает без VPN"]')
    expect(page.locator('.info[data-app="www.ozon.ru"]')).to_contain_text('открытые данные')
    expect(page.locator('.info[data-app="lucide.dev"]')).to_contain_text('4 из 5')
    expect(page.locator('.info[data-app="cloud.mail.ru"]')).to_have_count(0)
    expect(page.locator('.info[data-app="www.wildberries.ru"]')).to_have_count(0)
    expect(page.locator('.info[data-app="chatgpt.com"]')).to_have_count(0)
    page.select_option('#topicPick','Покупки')
    expect(page.locator('.info[data-app="www.ozon.ru"]')).to_be_visible()
    expect(page.locator('.info[data-app="lucide.dev"]')).to_have_count(0)
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
    page.evaluate("Date.now=()=>Date.parse('2027-01-03T20:00:00+03:00')")
    page.locator('#categories').get_by_text('Работает без VPN',exact=True).click()
    expect(page.locator('.info')).to_have_count(1)
    expect(page.locator('.info')).to_have_attribute('data-app','lucide.dev')
    page.close()


def pulse_features(page):
    page.set_default_timeout(6500)
    page.set_viewport_size({'width':320,'height':750})
    load(page, True)
    page.click('[data-close=authModal]')
    page.click('[data-period=day]')
    expect(page.locator('#weekList button').first).to_contain_text('Notion')
    page.click('#trendsOpen')
    expect(page.locator('.info').first).to_have_attribute('data-app','www.notion.com')
    page.click('[data-tab=today]')
    page.click('[data-period=stars]')
    expect(page.locator('#weekList button').first).to_contain_text('Lucide')
    page.click('#askNow')
    page.click('#goalDemo')
    expect(page.locator('#goalCards .matchCard').first).to_have_attribute('data-app','www.photopea.com')
    expect(page.locator('#goalStatus')).to_contain_text('регистрации')
    page.fill('#goalText','склеить два PDF')
    page.click('#goalForm button[type=submit]')
    expect(page.locator('#goalCards .matchCard').first).to_have_attribute('data-app','tools.pdf24.org/ru')
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
    page.click('[data-tab=today]')
    page.click('[data-period=day]')
    page.locator('#weekList button').first.click()
    page.click('#detailContent [data-save]')
    page.route('https://www.notion.com/**',lambda r:r.fulfill(status=200,body=''))
    page.click('#autoCheck')
    expect(page.locator('#checkHistory')).to_contain_text('Есть ответ')
    page.click('#autoCheck')
    page.click('#clearChecks')
    expect(page.locator('#clearChecks')).to_be_hidden()
    page.click('[data-close=detailModal]')
    expect(page.locator('#personalNews')).to_contain_text('Notion')
    page.click('#dismissNews')
    expect(page.locator('#personalNews')).to_be_hidden()
    page.click('#premiumOpen')
    page.click('.termChoice button:last-child')
    expect(page.locator('.termChoice button:last-child')).to_have_attribute('aria-pressed','true')
    page.click('#businessBody button.btn')
    expect(page.locator('#authModal')).to_be_visible()
    page.close()


def news_links_and_search(page):
    page.set_default_timeout(6500)
    page.set_viewport_size({'width':320,'height':750})
    load(page,True)
    page.click('[data-close=authModal]')
    page.evaluate("Object.defineProperty(navigator,'share',{value:async d=>window.testShare=d.url})")
    title=page.locator('.headline strong').first.inner_text()
    page.locator('.headline').first.click()
    expect(page.locator('.story h2')).to_have_text(title)
    expect(page.locator('.readToggle')).to_have_attribute('aria-pressed','true')
    page.click('.shareStory')
    assert page.evaluate('testShare')==page.url and '#news/' in page.url
    page.reload()
    expect(page.locator('.story h2')).to_have_text(title)
    page.click('#backToFeed')
    assert page.url.endswith('#news')
    page.click('[data-tab=search]')
    page.fill('#search','Чем заменить YouTube?')
    expect(page.locator('.info[data-app="rutube.ru"]')).to_be_visible()
    expect(page.locator('.info[data-app="www.youtube.com"]')).to_have_count(0)
    page.click('.info[data-app="rutube.ru"]')
    page.locator('#detailModal .modal-box').evaluate('el=>el.scrollTop=500')
    expect(page.locator('#cardDock')).to_be_visible()
    page.click('#dockSave')
    expect(page.locator('#dockSave')).to_have_attribute('aria-pressed','true')
    page.evaluate("Object.defineProperty(navigator,'share',{value:async d=>window.testShare=d.url})")
    page.click('#dockShare')
    assert page.evaluate('testShare')==URL+'?app=rutube.ru'
    page.click('#findSimilar')
    expect(page.locator('.info[data-app="www.youtube.com"]')).to_be_visible()
    expect(page.locator('.info[data-app="rutube.ru"]')).to_have_count(0)
    page.click('.info[data-app="www.youtube.com"]')
    assert page.locator('#detailModal .modal-box').evaluate('el=>el.scrollTop')==0
    page.locator('#detailModal .modal-box').evaluate('el=>el.scrollTop=500')
    expect(page.locator('#cardDock')).to_be_visible()
    page.click('[data-close=detailModal]')
    page.click('[data-tab=today]')
    page.click('#setup')
    page.click('#guideSteps button:last-child')
    expect(page.locator('#guideCount')).to_have_text('3 / 3')
    page.locator('#guideScene').evaluate("""el=>{
      const touch=x=>new Touch({identifier:1,target:el,clientX:x,clientY:20});
      el.dispatchEvent(new TouchEvent('touchstart',{touches:[touch(20)]}));
      el.dispatchEvent(new TouchEvent('touchend',{changedTouches:[touch(112)]}));
    }""")
    expect(page.locator('#guideCount')).to_have_text('2 / 3')
    page.close()


def v5_features(page):
    page.set_default_timeout(8000)
    page.set_viewport_size({'width':390,'height':844})
    load(page, True)
    page.click('[data-close=authModal]')
    page.click('#askNow')
    page.click('#goalDemo')
    page.locator('#context5 button').first.click()
    expect(page.locator('#free4')).to_be_checked()
    expect(page.locator('#dialog5 .asked5')).to_have_count(2)
    page.click('#new5')
    expect(page.locator('#free4')).not_to_be_checked()
    page.fill('#goalText','Сравни Vue и React')
    page.click('#goalForm button[type=submit]')
    page.locator('#context5 button').last.click()
    expect(page.locator('#comparison')).to_contain_text('Стоимость')
    page.keyboard.press('Escape')
    assert not page.evaluate('window.stats5calls')
    page.click('[data-tab=saved]')
    page.click('#options summary')
    page.check('#stats5')
    page.wait_for_function("window.stats5calls?.[0].kind==='visit'")
    page.uncheck('#stats5')
    page.wait_for_function("window.stats5calls?.[1].kind==='erase'")
    assert page.evaluate('stats5calls[0].device===stats5calls[1].device')

def v4_features(page):
    page.set_default_timeout(7000)
    page.set_viewport_size({'width':320,'height':750})
    load(page, True)
    page.click('[data-close=authModal]')
    page.click('#openSets')
    expect(page.locator('#list4 button[data-app]')).to_have_count(2)
    page.click('#list4 button[data-app="vuejs.org"]')
    page.click('#follow4')
    expect(page.locator('#follow4')).to_have_attribute('aria-pressed','true')
    page.evaluate("Object.defineProperty(navigator,'share',{value:async d=>window.testShare=d.url})")
    page.click('#previewShare4')
    assert page.evaluate('testShare')==URL+'directory/vuejs.org.html'
    page.keyboard.press('Escape')
    page.click('[data-tab=news]')
    page.click('[data-feed=following]')
    expect(page.locator('#newsItems')).to_contain_text('Vue · v3.0')
    page.click('[data-tab=today]')
    page.click('#openMap')
    page.select_option('#mapMode','issues')
    page.click('#map4 [data-app="www.wildberries.ru"]')
    page.click('.weekPanel summary')
    expect(page.locator('#week4 span')).to_have_count(7)
    page.keyboard.press('Escape')
    page.click('#askNow')
    page.click('#goalDemo')
    page.check('#free4')
    expect(page.locator('#goalCards .matchCard').first).to_have_attribute('data-app','www.photopea.com')
    page.uncheck('#free4')
    page.check('#ru4')
    page.fill('#goalText','Сравни Vue и React')
    page.click('#goalForm button[type=submit]')
    expect(page.locator('#goalCards .matchCard')).to_have_count(2)
    page.click('#compare4')
    expect(page.locator('#comparison')).to_contain_text('Стоимость')
    page.keyboard.press('Escape')
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')

def v3_features(page):
    page.set_default_timeout(7000)
    page.set_viewport_size({'width':375,'height':812})
    load(page, True)
    page.click('[data-close=authModal]')
    page.click('#nextCover')
    page.click('#layoutOpen')
    page.locator('#blockChoices input').first.uncheck()
    expect(page.locator('#editorShelf')).to_be_hidden()
    page.click('#resetLayout')
    expect(page.locator('#blockChoices input').first).to_be_checked()
    page.click('[data-period=month]')
    expect(page.locator('#weekList button').first).to_contain_text('20')
    page.click('[data-period=rising]')
    expect(page.locator('#weekList button').first).to_contain_text('+4')
    page.click('#askNow')
    page.fill('#goalText','погода на следующую неделю')
    page.click('#goalForm button[type=submit]')
    expect(page.locator('#modelTag')).to_contain_text('Нейросеть')
    expect(page.locator("#modelTag")).to_contain_text("огода")
    expect(page.locator("#goalCards .matchCard").first).to_be_visible()
    page.locator('#goalCards .matchCard').first.click()
    page.click('#conditionBox summary')
    expect(page.locator('#conditions')).to_be_visible()
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')

def seven_features(page):
    page.set_default_timeout(6500)
    page.set_viewport_size({'width':390,'height':844})
    load(page,True)
    page.click('[data-close=authModal]')
    expect(page.locator('#dailyLead')).to_be_visible()
    expect(page.locator('#dailyMix button')).to_have_count(5)
    assert page.locator('#dailyLead').get_attribute('data-app') not in page.locator('#dailyMix button').evaluate_all("bs=>bs.map(b=>b.dataset.app)")
    first=page.inner_text('#motto')
    page.click('#flipMotto')
    assert first!=page.inner_text('#motto')
    expect(page.locator('#weekList button').first).to_contain_text('Lucide')
    page.click('#setup')
    page.click('#guideNext')
    expect(page.locator('#guideCount')).to_have_text('2 / 3')
    page.click('#guideNext')
    expect(page.locator('#guideCopy')).to_contain_text('Добавить')
    page.click('#guidePrev')
    expect(page.locator('#guideCount')).to_have_text('2 / 3')
    page.click('[data-tab=search]')
    for term in ['Хочу обработать фотографию','Нужен бесплатный аналог Photoshop']:
        page.fill('#search',term)
        expect(page.locator('.info').first).to_have_attribute('data-app','www.photopea.com')
    page.locator('.info').first.click()
    expect(page.locator('#serviceBenefits')).to_contain_text('PSD')
    page.get_by_role('button',name='Отзывы',exact=True).first.click()
    expect(page.locator('#reviewHeading')).to_be_in_viewport()
    page.click('[data-close=detailModal]')
    page.click('[data-tab=news]')
    page.fill('#search','Notion')
    story=page.locator('.story').first
    story.locator('.pinStory').click()
    expect(story.locator('.pinStory')).to_have_attribute('aria-pressed','true')
    story.locator('.readToggle').click()
    page.click('[data-feed=unread]')
    expect(page.locator('.story .readToggle[aria-pressed=true]')).to_have_count(0)
    page.reload()
    page.click('[data-feed=pins]')
    expect(story).to_contain_text('Notion')
    story.locator('[data-app]').click()
    expect(page.locator('#cardTimeline a').first).to_have_attribute('href',re.compile('^https://'))
    page.locator('#detailContent [data-save]').click()
    page.click('[data-close=detailModal]')
    page.click('[data-feed=personal]')
    expect(page.locator('.story [data-app="www.notion.com"]').first).to_be_visible()
    page.click('[data-feed=pins]')
    story.locator('.pinStory').click()
    expect(page.locator('.story')).to_have_count(0)
    page.close()


def profile_design(page):
    page.set_default_timeout(6000)
    page.set_viewport_size({'width':320,'height':660})
    load(page,True)
    expect(page.locator('#loginArt')).to_be_visible()
    page.click('[data-auth-mode=signup]')
    expect(page.locator('#authPassword')).to_have_attribute('placeholder','Не менее 6 символов')
    page.click('[data-auth-mode=login]')
    page.fill('#authPassword','test-passphrase')
    page.click('#authSubmit')
    expect(page.locator('#avatarLetter')).to_be_visible()
    assert page.locator('#authModal .modal-box').evaluate('el=>el.scrollWidth<=el.clientWidth')
    page.click('#profileCount')
    expect(page.locator('[data-tab=saved]')).to_have_attribute('aria-pressed','true')
    page.click('[data-tab=today]')
    expect(page.locator('#alerts .newStack .tile')).to_have_count(3)
    page.click('#options summary')
    page.uncheck('#updates')
    expect(page.locator('#alerts')).to_be_hidden()
    page.check('#updates')
    expect(page.locator('#alerts')).to_be_visible()
    page.close()


def bulletin_features(page):
    items = json.loads(Path("news.json").read_text())
    assert len({(i["app"],i["date"],i["title"]) for i in items}) == len(items)
    page.set_default_timeout(5500)
    page.set_viewport_size({"width":320,"height":760})
    load(page,False)
    page.click('[data-close=authModal]')
    page.click('[data-tab=news]')
    assert page.url.endswith('#news')
    stories = page.locator('#newsItems .story')
    expect(stories.first).to_be_visible()
    expect(page.locator('#catalog')).to_be_hidden()
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth && [...document.querySelectorAll("#newsFilters button")].every(b=>b.scrollWidth<=b.clientWidth)')
    page.click('[data-feed=apps]')
    page.fill('#search','Notion')
    page.locator('.storyLink').first.click()
    expect(page.locator('.readToggle')).to_have_attribute('aria-pressed','true')
    first_url=page.url
    page.locator('.nextStory').first.click()
    assert page.url!=first_url
    assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
    page.click('#backToFeed')
    expect(page.locator('#search')).to_have_value('Notion')
    expect(page.locator('[data-feed=apps]')).to_have_attribute('aria-pressed','true')
    expect(page.locator('#nextStories')).to_be_hidden()
    expect(page.locator('#newsItems .newsFoot a').first).to_have_attribute('href',re.compile('^https://'))
    page.locator('#newsItems [data-app="www.notion.com"]').first.click()
    save = page.locator('#detailContent [data-save]').first
    save.click()
    expect(save).to_be_enabled()
    page.click('#appNews')
    expect(page.locator('#removeScope')).to_be_visible()
    page.click('[data-feed=saved]')
    expect(page.locator('#newsItems [data-app="www.notion.com"]').first).to_be_visible()
    page.click('[data-feed=veylo]')
    expect(stories.first).to_be_visible()
    page.click('[data-feed=new]')
    expect(stories).to_have_count(12)
    page.click('#moreNews')
    expect(stories).to_have_count(24)
    page.reload()
    expect(stories.first).to_be_visible()
    page.click('[data-tab=catalog]')
    expect(page.locator('#newsPage')).to_be_hidden()
    assert '#news' not in page.url
    page.close()


def discovery_features(page):
    page.set_viewport_size({'width':320,'height':750})
    load(page,False)
    page.click('[data-close=authModal]')
    expect(page.locator('#journeys button')).to_have_count(4)
    expect(page.locator('#galleryRail [data-app]')).to_have_count(18)
    page.click('#galleryRail .nextScreens')
    expect(page.locator('#galleryRail [data-app]')).to_have_count(36)
    page.click('#tune')
    page.locator('#interestForm').get_by_text('Фото',exact=True).click()
    page.click('#applyTopics')
    expect(page.locator('#personal button').first).to_be_visible()
    page.reload()
    page.click('#tune')
    expect(page.locator('#interestForm').get_by_text('Фото',exact=True)).to_have_attribute('aria-pressed','true')
    page.click('#clearTopics')
    page.click('#applyTopics')
    page.click('#journeys button:first-child')
    expect(page.locator('.info')).to_have_count(8)
    page.click('[data-tab=search]')
    for term,path in [('еудупкфь','web.telegram.org'),('googel kepe','keep.google.com'),('проверить скорость интернета','fast.com')]:
        page.fill('#search',term)
        expect(page.locator('#hints [data-app="'+path+'"]')).to_be_visible()
    page.fill('#search','')
    expect(page.locator('#ideas button')).to_have_count(6)
    for position in range(6):
        page.locator('#ideas button').nth(position).click()
        expect(page.locator('#taskShelf')).to_be_hidden()
        expect(page.locator('#hints button').first).to_be_visible()
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.fill('#search','')
    page.fill('#search','vuejs.org')
    page.click('.info[data-app="vuejs.org"]')
    expect(page.locator('.cardTip dd')).to_have_count(2)
    assert page.locator('.summary [data-vector] svg').evaluate("""async el=>{
        const url=getComputedStyle(el).backgroundImage.slice(5,-2);
        const image=new Image();image.src=url;await image.decode();return image.naturalWidth>0
    }""")
    page.keyboard.press('Escape')

def cards(page):
    for width in [320,390,430,768,1280]:
        page.set_viewport_size({"width":width,"height":844})
        page.click('[data-tab=today]')
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        expect(page.locator('#heading')).to_contain_text('Больше открытий')
        if width==390:
            page.screenshot(path='/tmp/store.png')
            page.emulate_media(reduced_motion='reduce')
            assert page.locator('.sheetA').evaluate('el=>getComputedStyle(el).animationName')=='none'
            page.click('#steps button:nth-child(3)')
            expect(page.locator('#steps button:nth-child(3)')).to_have_attribute('aria-current','true')
            expect(page.locator('.promo.plum')).to_be_in_viewport(ratio=0.9)
            expect(page.locator('.welcome')).to_have_attribute('data-cover','2')
            expect(page.locator('#steps')).to_have_attribute('data-index','03 / 04')
            assert page.locator('.orbit').evaluate("e=>getComputedStyle(e).animationName")=='none'
            page.click('#steps button:first-child')
            expect(page.locator('#feature')).to_be_in_viewport(ratio=0.9)
            page.emulate_media(reduced_motion='no-preference')
        if width==1280:
            expect(page.locator('#bannerBar')).to_be_hidden()
            expect(page.locator('#steps')).to_be_hidden()
        expect(page.locator('.promo')).to_have_count(4)
        page.click('#feature')
        page.click('#detailContent details:has(ol) summary')
        expect(page.locator('#detailContent ol')).to_be_visible()
        expect(page.locator('.launch')).to_have_attribute('href','https://web.telegram.org/')
        page.click('[data-close=detailModal]')
        page.click('.promo.pink')
        expect(page.locator('.launch')).to_have_attribute('href','https://squoosh.app/')
        page.click('.related >> nth=0')
        expect(page.locator('.launch')).to_have_attribute('href','https://tinypng.com/')
        page.keyboard.press('Escape')
        page.click('.promo.plum')
        expect(page.locator('.launch')).to_have_attribute('href','https://chat.deepseek.com/')
        page.click('[data-close=detailModal]')
        page.click('[data-tab=catalog]')
        expect(page.locator('#showcase')).to_be_hidden()
        expect(page.locator('#steps')).to_be_hidden()
        expect(page.locator('#tagline')).to_contain_text('От банков')
        expect(page.locator('#resultCount')).to_contain_text('1001')
        expect(page.locator('.info .tile svg')).to_have_count(48)
        expect(page.locator('[data-app].info')).to_have_count(48)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.get_by_role('button',name='Банки',exact=True).click()
        expect(page.locator('.info')).to_have_count(8)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.fill('#search','тинькофф')
        expect(page.locator('.info')).to_have_count(1)
        page.click('.info')
        expect(page.locator('.launch')).to_have_attribute('href','https://www.tbank.ru/')
        page.keyboard.press('Escape')
        page.fill('#search','')
        page.get_by_role('button',name='Удалённые из App Store').click()
        expect(page.locator('.info')).to_have_count(12)
        page.click('.info[data-app="apteka-april.ru"]')
        expect(page.locator('.launch')).to_have_attribute('href','https://apteka-april.ru/')
        expect(page.locator('#detailContent')).to_contain_text('Удаление из App Store не подтверждено')
        expect(page.locator('#detailContent .evidence')).to_have_count(0)
        page.keyboard.press('Escape')
        expect(page.locator('#collectionNote')).to_be_visible()
        page.get_by_role('button',name='Карты',exact=True).click()
        expect(page.locator('.info')).to_have_count(5)
    page.click('[data-tab=search]')
    page.fill('#search','апрель аптека')
    expect(page.locator('.info')).to_have_attribute('data-app','apteka-april.ru')
    page.fill('#search','телеграм')
    expect(page.locator('.info')).to_have_count(1)
    page.click('.info')
    page.click('#detailContent [data-save]')
    page.reload()
    page.click('[data-tab=saved]')
    expect(page.locator('.info')).to_have_count(1)
    page.click('.row [data-save]')
    expect(page.locator('.info')).to_have_count(0)
    load(page,False)
    page.click('[data-close=authModal]')
    page.click('#allApps')
    page.evaluate('''()=>{for(let i=0;i<25&&!document.querySelector("#moreCards").hidden;i++)document.querySelector('#moreCards').click()}''')
    expect(page.locator('#moreCards')).to_be_hidden()
    expect(page.locator('.info')).to_have_count(1001)
    assert page.locator('.info').evaluate_all('(rows)=>new Set(rows.map(r=>r.dataset.app)).size')==1001
    assert page.locator('.rowDescription').evaluate_all('(nodes)=>new Set(nodes.map(n=>n.textContent)).size')==1001
    expect(page.locator('.info .photoTag')).to_have_count(SHOTS)
    expect(page.locator('.info .tile[data-art=fallback]')).to_have_count(0)
    expect(page.locator('.info .tile:is([data-art=image],[data-art=vector])')).to_have_count(1001)
    sources=json.loads(Path('icon-sources.json').read_text())
    marks=json.loads(re.search(r'const siteMarks=(.+?);', HTML)[1])
    assert len(marks)==281 and sorted(marks.values())==list(range(281))
    assert set(marks)==set(sources) and all(v.startswith("https://") for v in sources.values())
    expect(page.locator('.info .siteMark')).to_have_count(len(marks))
    assert page.locator('.info .siteMark').first.evaluate("""async el=>{
        const url=getComputedStyle(el).backgroundImage.slice(5,-2);
        const image=new Image();image.src=url;await image.decode();
        return image.naturalWidth===1632&&image.naturalHeight===1632;
    }""")
    assert page.locator('.rowDescription').evaluate_all("""nodes=>nodes.every(n=>n.textContent.trim().length>=25 && !/https?:|undefined|^Описание пока/.test(n.textContent))""")
    # Exercise every card in the browser without repeated cross-process lookups.
    for offset in range(0,1001,25):
        page.evaluate("""offset=>{
          for(const button of [...document.querySelectorAll('.info')].slice(offset,offset+25)){
            button.click();
            const link=document.querySelector('.launch');
            if(link.href!==new URL('https://'+button.dataset.app).href)throw Error(button.dataset.app);
            if(document.querySelector('.domainBar b').textContent!==new URL(link.href).hostname ||
               !document.querySelector('.cardTip p')?.textContent || !document.querySelector('.cardTopic')?.textContent ||
               document.querySelector('#relatedCards [data-app="'+button.dataset.app+'"]'))throw Error(button.dataset.app);
            if(document.querySelector('#detailContent .summary p').textContent!==button.querySelector('.rowDescription').textContent ||
               document.querySelector('#detailContent .summary .tile').outerHTML!==button.querySelector('.tile').outerHTML)throw Error(button.dataset.app);
            const ref=document.querySelector('.evidence');
            if(ref&&!['www.interfax.ru','www.rbc.ru'].includes(new URL(ref.href).hostname))throw Error(ref.href);
            document.querySelector('[data-close=detailModal]').click();
          }
        }""",offset)


def plus_features(page):
    page.set_viewport_size({'width':390,'height':844})
    page.add_init_script("""window.SpeechRecognition=class {
     start(){this.onresult({results:[[{transcript:'сжать фото'}]]});setTimeout(()=>this.onend(),10)}
    }""")
    load(page,True)
    page.click('[data-close=authModal]')
    page.click('[data-tab=catalog]')
    page.click('#sectionsOpen')
    page.fill('#findSection','несуществующий')
    expect(page.locator('#noSection')).to_be_visible()
    page.fill('#findSection','банки.ру')
    expect(page.locator('#allSections button:visible')).to_contain_text('Финансы')
    page.fill('#findSection','банки')
    page.locator('#allSections button:visible').click()
    expect(page.locator('.info')).to_have_count(8)
    page.click('#filterButton')
    page.select_option('#sortBy','name')
    expect(page.locator('.info').first).to_contain_text('Альфа')
    page.check('#rfOnly')
    expect(page.locator('#resultCount')).to_contain_text('· 0')
    page.click('#resetTools')
    expect(page.locator('.info')).to_have_count(8)
    page.locator('#categories').get_by_text('Все',exact=True).click()
    page.check('#shotsOnly')
    expect(page.locator('#resultCount')).to_contain_text(str(SHOTS))
    page.check('#rfOnly')
    expect(page.locator('.info[data-app="lucide.dev"]')).to_be_visible()
    expect(page.locator('.info[data-app="cloud.mail.ru"]')).to_have_count(0)
    page.click('[data-tab=today]')
    page.click('#setup')
    expect(page.locator('#options details')).to_have_attribute('open','')
    page.click('[data-list="Сбои сегодня"]')
    expect(page.locator('.info')).to_have_count(1)
    expect(page.locator('.info')).to_contain_text('Жалоб сегодня · 2')
    page.click('[data-tab=today]')
    page.click('[data-list="Надёжность"]')
    expect(page.locator('.info')).to_have_count(1)
    expect(page.locator('.info')).to_contain_text('80%')
    page.click('[data-tab=search]')
    page.click('#mic')
    expect(page.locator('#hints [data-app="squoosh.app"]')).to_be_visible()
    page.click('#hints [data-app="squoosh.app"]')
    expect(page.locator('.launch')).to_have_attribute('href','https://squoosh.app/')
    page.evaluate("Object.defineProperty(navigator,'clipboard',{value:{writeText:async text=>window.siteCopy=text},configurable:true})")
    page.click('#copySite')
    assert page.evaluate('siteCopy')=='https://squoosh.app/'
    page.click('#relatedCards [data-app="tinypng.com"]')
    expect(page.locator('#cardPrev')).to_be_visible()
    page.click('#cardPrev')
    expect(page.locator('.launch')).to_have_attribute('href','https://squoosh.app/')
    page.keyboard.press('Escape')
    page.goto(URL+'?app=www.tvtime.com')
    expect(page.locator('.cardTip')).to_contain_text('прощальное')
    expect(page.locator('#detailContent details:has(ol)')).to_have_count(0)
    page.goto(URL+'?list=lucide.dev,not-a-site,vuejs.org,vuejs.org')
    expect(page.locator('#publicItems button')).to_have_count(2)
    page.click('#saveList')
    page.click('[data-tab=saved]')
    expect(page.locator('.info')).to_have_count(2)
    page.evaluate("window.isOwner=true;emitAuth('SIGNED_IN',userSession)")
    page.click('#accountOpen')
    page.set_input_files('#avatarFile','veylo-192.png')
    expect(page.locator('#avatarPreview')).to_be_visible()
    page.click('#syncPrefs')
    expect(page.locator('#prefsNote')).to_contain_text('Сохранено')
    page.click('#clearAvatar')
    page.click('#retryPrefs')
    expect(page.locator('#avatarPreview')).to_be_visible()
    page.click('#studioOpen')
    page.click('[data-pane=diagnostics]')
    expect(page.locator('#studioBody')).to_contain_text('42 переходов')
    expect(page.locator('#auditResult')).to_contain_text(str(json.loads(Path('link-report.json').read_text())['total']))
    page.fill('#auditQuery','mkb.ru')
    expect(page.locator('#auditResult')).to_contain_text('МКБ Онлайн')
    page.fill('#auditQuery','')
    page.select_option('#auditGroup','2')
    expect(page.locator('#auditResult')).to_contain_text('Ошибка сети')
    page.set_input_files('#auditFile',{'name':'bad.csv','mimeType':'text/csv','buffer':b'bad'})
    expect(page.locator('#auditMsg')).to_contain_text('Проверьте')
    csv=b'service,HTTP HEAD,HTTP GET,final status,classification\nlucide.dev,404,410,410,missing\n'
    page.set_input_files('#auditFile',{'name':'links.csv','mimeType':'text/csv','buffer':csv})
    expect(page.locator('#auditResult')).to_contain_text('HTTP 410')
    page.get_by_text('Баннеры',exact=True).click()
    expect(page.locator('#entryFilter')).to_have_value('banners')


def extensions(page):
    page.set_viewport_size({'width':320,'height':660})
    load(page,True)
    page.click('[data-auth-mode=signup]')
    page.fill('#authPassword','test-passphrase')
    page.click('#authSubmit')
    expect(page.locator('#authStatus')).to_contain_text('создан')
    page.click('[data-auth-mode=login]')
    page.fill('#authPassword','test-passphrase')
    page.click('#authSubmit')
    expect(page.locator('#profileName')).to_be_visible()
    page.click('[data-close=authModal]')
    expect(page.locator('#alerts')).to_contain_text('· 501 →')
    page.click('#alerts')
    expect(page.locator('#alertsList button')).to_have_count(501)
    page.click('#alertsList [data-app="mkb.ru/mobile"]')
    page.keyboard.press('Escape')
    expect(page.locator('#newLabel')).to_have_text('Новинки · 500')
    page.click('#alerts')
    expect(page.locator('#alertsList [data-app="mkb.ru/mobile"]')).to_have_count(0)
    page.click('#readAll')
    expect(page.locator('#alerts')).to_be_hidden()
    page.click('[data-tab=catalog]')
    page.fill('#search','vuejs.org')
    page.click('.info[data-app="vuejs.org"]')
    page.click('#detailContent [data-save]')
    page.once('dialog',lambda d:d.accept('Сайты'))
    page.click('#picker button')
    expect(page.locator('#picker')).to_contain_text('✓ Сайты')
    page.evaluate("Object.defineProperty(navigator,'share',{value:async d=>window.testShare=d.url})")
    page.click('#shareApp')
    assert page.evaluate('testShare')==URL+'?app=vuejs.org'
    page.click('#addCompare')
    page.fill('#search','react.dev')
    page.click('.info[data-app="react.dev"]')
    page.click('#addCompare')
    expect(page.locator('#comparison .matrix [data-app]')).to_have_count(2)
    page.click('[data-close=compareModal]')
    page.click('#compareClear')
    page.click('[data-tab=saved]')
    page.select_option('#folders select','0')
    expect(page.locator('.info')).to_have_count(1)
    page.once('dialog',lambda d:d.accept())
    page.get_by_text('Поделиться подборкой',exact=True).click()
    assert page.evaluate('testShare')==URL+'?list=vuejs.org'
    page.select_option('#folderCover4 select','2')
    page.once('dialog',lambda d:d.accept())
    page.get_by_text('Поделиться подборкой',exact=True).click()
    assert page.evaluate('testShare')==URL+'?list=vuejs.org&cover=2'
    page.evaluate("window.isOwner=true;emitAuth('SIGNED_IN',userSession)")
    page.click('#accountOpen')
    page.click('#studioOpen')
    page.click('[data-pane=import]')
    page.fill('#csvText','Название;Ссылка;Раздел;Описание\nVue;https://www.vuejs.org/;Тест;Повтор\nПроба;https://example.org;Работа;"Тест; CSV"\nОшибка;http://invalid;Тест;Нельзя')
    page.locator('#importActions').get_by_text('Проверить').click()
    expect(page.locator('#importReview')).to_contain_text('Пропущено · 2')
    page.once('dialog',lambda d:d.accept())
    page.locator('#importReview button').click()
    expect(page.locator('#studioStatus')).to_contain_text('Добавлено · 1')
    page.click('[data-pane=shelves]')
    page.fill('#findSlot','react.dev')
    page.locator('#slotHits button').first.click()
    page.get_by_text('Сохранить подборку',exact=True).click()
    expect(page.locator('#studioStatus')).to_contain_text('Подборка сохранена')
    page.click('[data-pane=log]')
    expect(page.locator('#studioBody')).to_contain_text('Импорт')
    page.click('[data-pane=backup]')
    with page.expect_download() as download:
        page.get_by_text('Скачать JSON',exact=True).click()
    assert len(json.loads(download.value.path().read_text())['base'])==1001
    page.click('[data-close=studioModal]')
    page.click('[data-tab=today]')
    expect(page.locator('#editorStrip button')).to_have_count(1)
    assert page.evaluate('document.documentElement.scrollWidth<=innerWidth')
    page.goto(URL+'?app=vuejs.org')
    expect(page.locator('#detailTitle')).to_have_text('Vue')


with sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=os.getenv("CHROMIUM_PATH"))
    page = browser.new_page(viewport={"width": 390, "height": 844})
    page.set_default_timeout(4000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    recovery(page)
    sync_bookmarks(page)
    cards(page)
    community(page)
    studio(page)
    # Use a first-time visitor for the unread-updates scenario.
    fresh = browser.new_page(viewport={"width": 320, "height": 660})
    fresh.set_default_timeout(6000)
    fresh.on("pageerror", lambda error: errors.append(str(error)))
    extensions(fresh)
    features=browser.new_page()
    features.on("pageerror", lambda error: errors.append(str(error)))
    features.set_default_timeout(6500)
    plus_features(features)
    discovery_features(browser.new_page())
    motion_features(browser.new_page())
    bulletin_features(browser.new_page())
    profile_design(browser.new_page())
    v5_features(browser.new_page())
    v4_features(browser.new_page())
    v3_features(browser.new_page())
    seven_features(browser.new_page())
    news_links_and_search(browser.new_page())
    pulse_features(browser.new_page())
    category_access(browser.new_page())
    assert not errors, errors
    browser.close()
    print("PASS: missing SDK, recovery, catalog, bookmarks, mobile layouts and links")
