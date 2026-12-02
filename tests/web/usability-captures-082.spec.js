import {test,expect} from '@playwright/test';
import {mkdirSync,writeFileSync,existsSync} from 'node:fs';

for(const [theme,width] of [['light',1440],['dark',390]])test(`core workspaces remain readable in ${theme} at ${width}px`,async({page})=>{
 await page.setViewportSize({width,height:1000});await page.emulateMedia({colorScheme:theme,reducedMotion:'reduce'});
 const stage=process.env.AEROSCIENCE_082_CAPTURE_STAGE;
 for(const [name,route,ready] of [['missions','#missions','#missions-catalog'],['research','#my-research','#my-templates'],['organizations','#organizations','#research-organizations']]){
  await page.goto('/'+route);await expect(page.locator(ready)).toBeVisible();await expect(page.locator('#workspace')).toBeVisible();
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),name).toBe(true);
  if(stage==='before'||stage==='after'){
   const folder=`docs/roadmap/images/v082/${stage}`;mkdirSync(folder,{recursive:true});
   if(stage==='before'&&existsSync(`${folder}/${name}-${theme}-${width}.png`))throw Error('The committed P01 baseline already exists. Use a new review directory for a different baseline.');
   await page.evaluate(stage=>{document.getElementById('v082-capture-label')?.remove();const label=document.createElement('p');label.id='v082-capture-label';label.textContent=`v0.8.2 ${stage} — synthetic browser fixture; installed Windows/MSFS/X-Plane acceptance Not Tested`;label.style.cssText='margin:0;padding:6px 10px;font:12px sans-serif;background:#162330;color:#fff;position:relative;z-index:1000';document.body.prepend(label);},stage);
   await page.evaluate(()=>{scrollTo(0,0);document.getElementById('main-content').scrollTop=0;});
   await page.screenshot({path:`${folder}/${name}-${theme}-${width}.png`});
   writeFileSync(`${folder}/${name}-${theme}-${width}.json`,JSON.stringify({stage,theme,width,route:page.url(),fixture:'Synthetic local browser controller; no installed simulator acceptance'},null,2)+'\n');
  }
 }
});
