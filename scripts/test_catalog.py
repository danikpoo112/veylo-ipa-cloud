"""Offline catalog regressions. Requires Playwright and Chromium."""
import os
from pathlib import Path

from playwright.sync_api import expect, sync_playwright

HTML = Path("index.html").read_text()
URL = "https://catalog.test/veylo-ipa-cloud/"
SDK = """
const userSession = {user:{id:'test', email:'test@example.org'}};
window.saved = [];
window.pending = {};
window.supabase = {createClient: () => ({
  functions: {invoke: async (_, {body}) => {
    if (body.action === 'list-admin') return {data:{apps:[]}};
    if (body.action !== 'list-drive-ipas') throw new Error(body.action);
    window.driveRequests.push(body);
    return window.driveResponse;
  }},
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
    maybeSingle(){return {data:window.role ? {role:window.role} : null}},
    order(){
      if(table==='app_categories')return this;
      if(table==='catalog_public_apps'){this.data=['A','B'].map(id=>({id,name:id})); return this}
      if(table==='catalog_public_versions'){
        return new Promise(resolve=>pending[this.id]=resolve);
      }
      throw new Error(table);
    }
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
    page.click("[data-app=A]")
    page.click("[data-close=detailModal]")
    page.click("[data-app=B]")
    page.evaluate("pending.B({data:[{version:'B'}]})")
    page.evaluate("pending.A({data:[{version:'A'}]})")
    details = page.locator("#detailContent")
    expect(details).to_contain_text("Версия B")
    page.click("[data-close=detailModal]")
    page.click("[data-app=A]")
    page.click("[data-close=detailModal]")
    before = details.inner_html()
    page.evaluate("pending.A({error:true})")
    assert details.inner_html() == before


def drive(page):
    tab = page.locator("#driveTab")
    page.evaluate("window.driveRequests=[]; window.role='reviewer'; emitAuth('SIGNED_IN',userSession)")
    page.click("#adminOpen")
    expect(tab).to_be_hidden()
    assert page.evaluate("driveRequests") == []
    page.evaluate("window.role='editor'; emitAuth('TOKEN_REFRESHED',userSession)")
    page.evaluate("window.driveResponse={error:{context:{status:503}}}")
    tab.click()
    status = page.locator("#driveStatus")
    expect(status).to_contain_text("не подключена")
    page.evaluate("window.driveResponse={data:{ok:true,files:[]}}")
    page.click("#driveRefresh")
    expect(status).to_contain_text("пока нет")
    page.evaluate("driveResponse.data.next_page_token='next'")
    page.click("#driveRefresh")
    expect(status).to_contain_text("следующую")
    page.evaluate("""driveResponse.data={ok:true,files:[{name:'<b>test</b>.ipa',size_bytes:'42'}]}""")
    page.click("#driveMore")
    assert page.evaluate("driveRequests.at(-1).page_token") == "next"
    expect(page.locator("#driveList")).to_contain_text("<b>test</b>.ipa")
    expect(page.locator("#driveList")).to_contain_text("42 байт")
    assert not page.locator("#driveList a, #driveList b").count()
    page.evaluate("window.role=null; emitAuth('SIGNED_OUT',null)")
    expect(tab).to_be_hidden()
    expect(page.locator("#driveList")).to_be_empty()


with sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=os.getenv("CHROMIUM_PATH"))
    page = browser.new_page(viewport={"width": 390, "height": 844})
    page.set_default_timeout(4000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    recovery(page)
    cards(page)
    drive(page)
    assert not errors, errors
    browser.close()
    print("PASS: missing SDK, recovery, stale and closed card responses, Drive inventory")
