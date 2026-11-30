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
  for(const route of ['/sale-bills','/order-center','/suppliers','/inventory-transfer','/sales/commission/rules']){
    await page.goto(FRONT+route,{waitUntil:'domcontentloaded',timeout:30000});
    await page.waitForTimeout(2000);
    const info=await page.evaluate(()=>{
      const shell=document.querySelector('.wb-shell');
      const main=document.querySelector('.wb-main');
      const titleEl=document.querySelector('.page-title,.top .name,.topbar .name,.wb-top .name');
      const blocks=document.querySelectorAll('.el-table,.el-form,.el-card,.stat-card,.data-card,.panel').length;
      const hasDetail=!!document.querySelector('.el-descriptions,.detail-panel,.el-drawer,.el-dialog');
      const bodyLen=(document.body.innerText||'').trim().length;
      const allH1=document.querySelectorAll('h1,h2').length;
      return {url:location.pathname,shell:!!shell,main:main?main.getBoundingClientRect():null,title:titleEl?titleEl.textContent.trim():null,blocks,hasDetail,bodyLen,h1:allH1};
    });
    console.log(route, JSON.stringify(info));
    await page.screenshot({path:'D:/Users/ZXQL/ZXQL-WORK/.local/diag-'+route.replace(/\//g,'-')+'-1440.png',fullPage:false});
  }
  await browser.close();
})();
