import { chromium } from 'playwright';
import fs from 'node:fs';
const FRONT='http://127.0.0.1:15173';
const ENV_FILE='D:/Users/ZXQL/ZXQL-WORK/.local/MS-WB-PROTOTYPE12-DATA-FIX-D-DEMO-CLEANUP-01.env';
const env={};
for(const line of fs.readFileSync(ENV_FILE,'utf8').split(/\r?\n/)){
  const m=line.match(/^([A-Z0-9_]+)=(.*)$/); if(m) env[m[1]]=m[2];
}
(async()=>{
  const browser=await chromium.launch({headless:true});
  const ctx=await browser.newContext({viewport:{width:1440,height:1000}});
  const page=await ctx.newPage();
  await page.goto(FRONT+'/login',{waitUntil:'domcontentloaded'});
  await page.locator('input[placeholder="账号"]').first().fill(env.E2E_SUPER_ADMIN_USERNAME);
  await page.locator('input[placeholder="密码"]').first().fill(env.E2E_SUPER_ADMIN_PASSWORD);
  await page.getByRole('button',{name:/立即登录/}).click();
  await page.waitForTimeout(4000);
  const routes=['/sale-returns','/sales/commission/rules','/pos/shift','/inventory-transfer'];
  for(const route of routes){
    await page.goto(FRONT+route,{waitUntil:'domcontentloaded',timeout:30000});
    await page.waitForSelector('.wb-shell',{timeout:15000});
    await page.waitForTimeout(2000);
    const info=await page.evaluate(()=>{
      const blocks=document.querySelectorAll('.el-table,.el-form,.el-card,.stat-card,.data-card,.panel').length;
      const detail=!!document.querySelector('.el-descriptions,.detail-panel,.el-drawer,.el-dialog');
      const titleEl=document.querySelector('.page-title,.top .name,.topbar .name,.wb-top .name');
      return {blocks,detail,title:titleEl?titleEl.textContent.trim():null};
    });
    console.log(route, JSON.stringify(info));
  }
  await browser.close();
})();
