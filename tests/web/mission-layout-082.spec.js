import {test,expect} from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';

for(const [width,theme] of [[1440,'light'],[390,'dark']])test(`mission cards keep natural height and their own launch controls at ${width}px`,async({page})=>{
 await page.setViewportSize({width,height:1000});await page.emulateMedia({colorScheme:theme,reducedMotion:'reduce'});await page.goto('/#missions');
 const survey=page.getByRole('article',{name:'Terrain & Temperature Survey starter',exact:true}),neighbor=page.getByRole('article',{name:'Atmospheric Transect starter',exact:true});
 await expect(survey.getByRole('button',{name:'Fly Now',exact:true})).toBeEnabled();
 const before=await neighbor.boundingBox();const launchBefore=await neighbor.getByRole('button',{name:'Fly Now',exact:true}).boundingBox();
 await survey.getByText('Requirements & measurement details',{exact:true}).click();await expect(survey.getByLabel('Terrain Elevation',{exact:true})).toBeVisible();
 const after=await neighbor.boundingBox(),launchAfter=await neighbor.getByRole('button',{name:'Fly Now',exact:true}).boundingBox();expect(Math.abs(after.height-before.height)).toBeLessThan(2);expect(Math.abs((launchAfter.y-after.y)-(launchBefore.y-before.y))).toBeLessThan(2);
 if(width>900)expect((await survey.boundingBox()).height).toBeGreaterThan(after.height+100);
 await neighbor.getByRole('button',{name:'Customize',exact:true}).focus();await expect(neighbor.getByRole('button',{name:'Customize',exact:true})).toBeFocused();
 expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1)).toBe(true);
 expect((await new AxeBuilder({page}).include('#missions-explorer').withTags(['wcag2a','wcag2aa','wcag21aa','wcag22aa']).analyze()).violations).toEqual([]);
});

test('instrument summaries identify useful capability and real source without changing configuration',async({page,request})=>{
 const before=await(await request.get('/api/instruments/configuration')).json(),writes=[];
 page.on('request',r=>{if(r.method()==='POST'&&new URL(r.url()).pathname!=='/api/session')writes.push(r.url());});
 await page.goto('/#science');const temperature=page.locator('.instrument-config[data-payload-instrument="ambient-temperature"]'),terrain=page.locator('.instrument-config[data-payload-instrument="terrain-scanner"]');
 await expect(temperature).toContainText('Investigate air temperature along your flight');await expect(temperature).toContainText('Source: Simulator telemetry');await expect(terrain).toContainText('Source: DEM/DSM elevation models');
 await expect(page.locator('.instrument-config[data-payload-instrument="thermal-imager"]')).toContainText('Source: Historical Landsat');
 expect(await(await request.get('/api/instruments/configuration')).json()).toEqual(before);expect(writes).toEqual([]);
});
