import {test,expect} from '@playwright/test';

test('late connection initialization preserves the active Help search and keyboard focus',async({page})=>{
 let release,arrived;
 const held=new Promise(resolve=>release=resolve),received=new Promise(resolve=>arrived=resolve);
 await page.route('**/api/display/units',async route=>{
  const response=await route.fetch();arrived();await held;await route.fulfill({response});
 });
 try{
  await page.goto('/#control');await received;
  await page.evaluate(async()=>{
   const {onUnitsChanged}=await import('/science-display.js');
   window.helpUnitsApplied=new Promise(resolve=>{const dispose=onUnitsChanged(()=>{dispose();resolve();});});
  });
  // The session is authorized and the user can navigate while the original
  // connection still awaits the real display-unit response.
  await page.goto('/#help');
  const search=page.getByRole('searchbox',{name:'Search Help topics',exact:true});
  await search.fill('compare');await expect(page.locator('.help-task:visible')).toHaveCount(1);
  const original=await search.elementHandle();
  release();await page.evaluate(()=>window.helpUnitsApplied);
  await page.evaluate(()=>new Promise(requestAnimationFrame));
  expect(await original.evaluate(element=>element.isConnected)).toBe(true);
  await expect(search).toHaveValue('compare');await expect(search).toBeFocused();
  await expect(page.locator('.help-task:visible')).toHaveCount(1);
  await page.locator('.help-task:visible').click();await expect(page.locator('.help-guide')).toContainText('Compare');
  await page.goto('/#history');await expect(page.getByRole('heading',{name:'Results & History',exact:true})).toBeVisible();
  await page.goto('/#help');await expect(search).toHaveValue('');await expect(page.locator('.help-task:visible')).toHaveCount(13);
 }finally{release();}
});

test('an unavailable bundled guide remains retryable on the same Help route',async({page})=>{
 let reads=0;
 await page.route('**/help/v0.8.2-pilot-workflow.md',route=>++reads===1
  ?route.fulfill({status:503,contentType:'text/plain',body:'Synthetic temporary guide failure.'}):route.continue());
 await page.goto('/#help');await expect(page.locator('.help-guide')).toContainText('This offline guide is unavailable');
 await page.evaluate(async()=>{
  const {helpCenter}=await import('/help-center.js');
  await helpCenter(document.getElementById('help'),()=>{throw Error('Reading bundled Help must not issue an application command.');});
 });
 await expect(page.locator('.help-guide')).toContainText('Pilot workflow and scientific sources');expect(reads).toBe(2);
});
