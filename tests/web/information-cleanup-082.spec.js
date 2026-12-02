import {test,expect} from '@playwright/test';

test('operational workspaces keep actions while general explanations are available in bundled Help',async({page})=>{
 const external=[],writes=[];
 page.on('request',r=>{const u=new URL(r.url());if(!['127.0.0.1','localhost'].includes(u.hostname))external.push(u.href);if(r.method()!=='GET'&&/submissions|science|organizations|downloads/.test(u.pathname))writes.push(u.pathname);});
 await page.route(/^https:\/\//,r=>r.abort());
 await page.goto('/#my-research');await expect(page.locator('#my-templates')).toBeVisible();
 for(const name of ['About Personal Research','What a template shares'])await expect(page.getByText(name,{exact:true})).toHaveCount(0);
 await expect(page.getByRole('button',{name:'Create Template',exact:true})).toBeVisible();await expect(page.getByRole('button',{name:'Import Template',exact:true})).toBeVisible();
 await page.goto('/#help?guide=v0.8.2-pilot-workflow.md');const guide=page.locator('.help-guide');
 await expect(guide.getByRole('heading',{name:'Pilot workflow and scientific sources',exact:true})).toBeVisible();
 for(const phrase of ['simulator-reported channels','Unknown dates, CRS or vertical datums remain unknown','A draft does not authorize delivery','ephemeral','modeled footprint or flight track is not measured coverage','Recording retains aircraft telemetry'])await expect(guide).toContainText(phrase);
 await page.goto('/#history');await expect(page.getByRole('heading',{name:'Results & History',exact:true})).toBeVisible();await expect(page.getByText('Available offline.',{exact:true})).toHaveCount(0);
 await expect(page.getByText('LOCAL-FIRST · NO CLOUD REQUIRED',{exact:true})).toHaveCount(0);expect(external).toEqual([]);expect(writes).toEqual([]);
});
