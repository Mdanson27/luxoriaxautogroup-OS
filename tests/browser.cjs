const { chromium }=require('playwright');
const assert=require('node:assert/strict');
(async()=>{
 const browser=await chromium.launch({headless:true});
 try{
 const page=await browser.newPage({viewport:{width:1440,height:900}});
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.route('https://esm.sh/**',r=>r.abort());
 await page.goto('http://127.0.0.1:8765/',{waitUntil:'domcontentloaded'});
 await page.locator('[data-gate-demo]').click();
 await page.locator('[data-lx="alerts"]').click();
 await page.getByRole('heading',{name:'Notifications',exact:true}).waitFor();
 assert.ok(await page.getByText('Chauffeur assignment').count());
 await page.locator('[data-read-all]').click();
 await page.locator('[data-group="Bookings & dispatch"]').click();
 assert.equal(await page.locator('nav [data-go="schedule"]').count(),0);
 await page.locator('nav [data-go="bookings"]').click();
 await page.getByRole('heading',{name:'Bookings & dispatch',exact:true}).waitFor();
 await page.locator('[data-cal-mode="dispatch"]').click();
 assert.ok(await page.locator('.booking-calendar table').count());
 await page.locator('[data-group="Fleet & service"]').click();
 await page.locator('nav [data-go="fleet"]').click();
 assert.equal(await page.locator('.official-vehicle').count(),9);
 await page.locator('[data-group="Finance & business documents"]').click();
 await page.locator('nav [data-go="payments"]').click();
 await page.locator('[data-act="new"]').click();
 await page.locator('[name="invoice"]').selectOption('I-1');
 await page.locator('[name="amount"]').fill('100000');
 await page.locator('[name="method"]').selectOption('Mobile money');
 await page.locator('[name="transactionId"]').fill('TEST-REF-001');
 await page.locator('#form button[type="submit"]').click();
 await page.locator('#view').getByText('TEST-REF-001',{exact:true}).waitFor();
 await page.locator('nav [data-go="ledger"]').click();
 await page.getByText('Journal totals: Balanced',{exact:true}).waitFor();
 assert.deepEqual(errors,[]);
 console.log('Browser smoke checks passed');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exit(1)});
