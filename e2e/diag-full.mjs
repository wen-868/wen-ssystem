import { chromium } from 'playwright';
import fs from 'node:fs';

const FRONT='http://127.0.0.1:15173';
const ENV_FILE='D:/Users/ZXQL/ZXQL-WORK/.local/MS-WB-PROTOTYPE12-DATA-FIX-D-DEMO-CLEANUP-01.env';
const VIEWPORTS=[{name:'1440x1000',width:1440,height:1000},{name:'1024x768',width:1024,height:768}];
const spec=JSON.parse(fs.readFileSync('D:/Users/ZXQL/ZXQL-WORK/projects/ms/evidence/MS-WB-PROTOTYPE12-PARITY-IMPLEMENT-01/tickets/wp01-red-spec.json','utf8'));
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
  for(const r of spec.specs){
    const route='/'+(r.prodRoute||'').replace(/^\//,'');
    if(route.includes(':')) continue;
    await page.goto(FRONT+route,{waitUntil:'domcontentloaded',timeout:30000});
    await page.waitForTimeout(2000);
    const info=await page.evaluate(()=>{
      const shell=document.querySelector('.wb-shell');
      const main=document.querySelector('.wb-main');
      const titleEl=document.querySelector('.page-title,.top .name,.topbar .name,.wb-top .name');
      const blocks=document.querySelectorAll('.el-table,.el-form,.el-card,.stat-card,.data-card,.panel').length;
      const hasDetail=!!document.querySelector('.el-descriptions,.detail-panel,.el-drawer,.el-dialog');
      const bodyLen=(document.body.innerText||'').trim().length;
      return {url:location.pathname,shell:!!shell,mainW:main?Math.round(main.getBoundingClientRect().width):0,title:titleEl?titleEl.textContent.trim():null,blocks,hasDetail,bodyLen};
    });
    console.log(r.ticket_id.padEnd(18), route.padEnd(30), 'shell='+info.shell+' mainW='+info.mainW+' title='+info.title+' blocks='+info.blocks+' detail='+info.hasDetail+' bodyLen='+info.bodyLen);
  }
  await browser.close();
})();
