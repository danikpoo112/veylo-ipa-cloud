"""Offline catalog regressions. Requires Playwright and Chromium."""
import os
from pathlib import Path

from playwright.sync_api import expect, sync_playwright

HTML = Path("index.html").read_text()
URL = "https://catalog.test/veylo-ipa-cloud/"
SDK = """
const userSession = {user:{id:'test', email:'test@example.org'}};
window.saved = [];

window.supabase = {createClient: () => ({
  auth: {
    getSession: () => ({data:{session:null}}),
    onAuthStateChange: callback => window.emitAuth = callback,
    resetPasswordForEmail: (email, options) => {
      window.redirect = options.redirectTo;
      return {};
    },
    updateUser: ({password}) => {
      saved.push(password);
      if (saved.length === 1) return {error: new Error('Rejected')};
      emitAuth('USER_UPDATED', userSession);
      return {};
    }
  },
  from: table => ({
    select(){return this},
    eq(key,id){this.id=id; return this},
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


def cards(page):
    for width in [320,390,430,768,1280]:
        page.set_viewport_size({"width":width,"height":844})
        page.click('[data-tab=today]')
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        if width==390: page.screenshot(path='/tmp/store.png')
        page.click('#feature')
        expect(page.locator('.launch')).to_have_attribute('href','https://web.telegram.org/')
        page.click('[data-close=detailModal]')
        page.click('[data-tab=catalog]')
        expect(page.locator('[data-app].info')).to_have_count(32)
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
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
    expect(page.locator('.info')).to_have_count(32)
    for button in page.locator('.info').all():
        button.click()
        assert page.locator('.launch').get_attribute('href').startswith('https://')
        page.click('[data-close=detailModal]')


with sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=os.getenv("CHROMIUM_PATH"))
    page = browser.new_page(viewport={"width": 390, "height": 844})
    page.set_default_timeout(4000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    recovery(page)
    cards(page)
    assert not errors, errors
    browser.close()
    print("PASS: missing SDK, recovery, catalog, bookmarks, mobile layouts and links")
