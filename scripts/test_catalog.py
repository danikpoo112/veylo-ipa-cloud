"""Offline catalog regressions. Requires Playwright and Chromium."""
import os
from pathlib import Path

from playwright.sync_api import expect, sync_playwright

HTML = Path("index.html").read_text()
URL = "https://catalog.test/veylo-ipa-cloud/"
SDK = """
const userSession = {user:{id:'test', email:'test@example.org'}};
window.leads={};window.saved = []; window.rows=[];

window.supabase = {createClient: () => ({
  auth: {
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
  rpc:async (method,{op,item,val,msg}={})=>{
    if(method==='store_discovery')return {data:{popular:['chatgpt.com'],scores:{},rf:{}}};
    if(op==='requests')return {data:{...window.leads}};
    if(op==='request')window.leads[item]='new';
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
    maybeSingle(){return {data:null}},
  })
})};
"""


def load(page, sdk):
    def respond(route):
        url = route.request.url
        if url == URL:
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
    expect(page.locator('.info')).to_have_count(68)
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
        page.fill('#businessBody textarea','Описание')
        page.click('#businessBody form button')
        expect(page.locator('[data-withdraw='+kind+']')).to_be_visible()
    for kind in ['premium','partner','promote','placement']:
        page.click('[data-withdraw='+kind+']')
    expect(page.locator('[data-withdraw]')).to_have_count(0)
    page.keyboard.press('Escape')
    page.reload()
    expect(page.locator('html')).to_have_class('dark')
    expect(page.locator('#newLabel')).to_have_text('Новинки')

def cards(page):
    for width in [320,390,430,768,1280]:
        page.set_viewport_size({"width":width,"height":844})
        page.click('[data-tab=today]')
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        if width==390: page.screenshot(path='/tmp/store.png')
        expect(page.locator('.promo')).to_have_count(4)
        page.click('#feature')
        page.click('#detailContent summary')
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
        expect(page.locator('.info .tile svg')).to_have_count(107)
        expect(page.locator('[data-app].info')).to_have_count(107)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.get_by_role('button',name='Банки',exact=True).click()
        expect(page.locator('.info')).to_have_count(6)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        page.fill('#search','тинькофф')
        expect(page.locator('.info')).to_have_count(1)
        page.click('.info')
        expect(page.locator('.launch')).to_have_attribute('href','https://www.tbank.ru/')
        page.keyboard.press('Escape')
        page.fill('#search','')
        page.get_by_role('button',name='Удалённые из App Store').click()
        expect(page.locator('.info')).to_have_count(10)
        expect(page.locator('#collectionNote')).to_be_visible()
        page.get_by_role('button',name='Карты',exact=True).click()
        expect(page.locator('.info')).to_have_count(3)
    page.click('[data-tab=search]')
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
    expect(page.locator('.info')).to_have_count(107)
    for button in page.locator('.info').all():
        button.evaluate('(button)=>button.click()')
        link = page.locator('.launch').get_attribute('href')
        assert link.startswith('https://')
        if page.locator('.evidence').count():
            assert page.locator('.evidence').get_attribute('href').startswith(('https://www.interfax.ru/','https://www.rbc.ru/'))
        page.keyboard.press('Escape')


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
    assert not errors, errors
    browser.close()
    print("PASS: missing SDK, recovery, catalog, bookmarks, mobile layouts and links")
