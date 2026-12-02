import {test,expect} from '@playwright/test';

async function empty(page){await page.route('**/api/organizations',route=>route.fulfill({json:{vaultAvailable:true,connections:[]}}));}

test('Organizations is independent, has a concise connect state, and Back/Forward restores the workspace and personal draft',async({page})=>{
 await empty(page);const writes=[];page.on('request',r=>{if(r.method()==='POST'&&/organizations|submissions|downloads/.test(new URL(r.url()).pathname))writes.push(r.url());});
 await page.goto('/#my-research');await page.getByRole('button',{name:'Create Template',exact:true}).click();await page.getByLabel('Test card name',{exact:true}).fill('Retain personal research draft');
 await page.locator('#organizations-navigation').click();await expect(page.locator('#organizations')).toBeVisible();await expect(page.locator('#my-research')).toBeHidden();await expect(page.locator('#missions-workspace')).toBeHidden();
 await expect(page.locator('#organizations-navigation')).toHaveAttribute('aria-current','page');await expect(page.locator('#organizations').getByRole('heading',{level:1,name:'Organizations',exact:true})).toBeFocused();
 const root=page.locator('#research-organizations');await expect(root).toContainText('No organizations connected.');await expect(root.getByRole('button',{name:'Connect to Organization',exact:true})).toBeVisible();
 await expect(root.getByRole('navigation',{name:'Organization tasks',exact:true})).toBeHidden();await expect(root.getByRole('heading',{name:'Prepared Organization Research',exact:true})).toHaveCount(0);
 await root.getByText('Server hosting',{exact:true}).click();await expect(root.getByRole('link',{name:'Create an Organization Server',exact:true})).toHaveAttribute('href','/organization-hosting.html');
 await page.goBack();await expect(page.locator('#my-research')).toBeVisible();await expect(page.getByLabel('Test card name',{exact:true})).toHaveValue('Retain personal research draft');
 await page.goForward();await expect(page.locator('#organizations')).toBeVisible();expect(writes).toEqual([]);
});

test('legacy organization and permission routes preserve exact query values in the independent workspace',async({page})=>{
 await empty(page);
 for(const route of ['#my-research?section=organizations&orgView=assignments&future=a%3Fb','#missions?orgView=evidence&future=a%3Fb']){
  await page.goto('/'+route);await expect(page.locator('#organizations')).toBeVisible();await expect(page.locator('#my-research')).toBeHidden();
  const hash=await page.evaluate(()=>location.hash);expect(hash.startsWith('#organizations?')).toBe(true);expect(new URLSearchParams(hash.split('?')[1]).get('future')).toBe('a?b');
 }
 await page.goto('/#my-research?connectOrganization=https%3A%2F%2Fresearch.example&permission=submitEvidence&future=a%3Fb');
 await expect(page.getByLabel('Organization server address',{exact:true})).toHaveValue('https://research.example');await expect(page.getByLabel('Organization server address',{exact:true})).toBeFocused();
 const q=new URLSearchParams(new URL(page.url()).hash.split('?')[1]);expect(q.get('permission')).toBe('submitEvidence');expect(q.get('future')).toBe('a?b');
});

test('late connection initialization reuses the current Organization controller and keyboard focus',async({page})=>{
 await empty(page);let release,entered;const gate=new Promise(r=>release=r),ready=new Promise(r=>entered=r);let reads=0;
 page.on('request',r=>{if(new URL(r.url()).pathname==='/api/organizations')reads++;});
 await page.route('**/api/display/units',async route=>{const response=await route.fetch();entered();await gate;await route.fulfill({response});});
 try{
  await page.goto('/#control');await ready;await page.evaluate(async()=>{const {onUnitsChanged}=await import('/science-display.js');window.orgUnitsApplied=new Promise(resolve=>{const unsubscribe=onUnitsChanged(()=>{unsubscribe();resolve();});});});
  await page.goto('/#organizations');const connect=page.getByRole('button',{name:'Connect to Organization',exact:true});await expect(connect).toBeVisible();await connect.focus();const original=await connect.elementHandle();
  release();await page.evaluate(()=>window.orgUnitsApplied);await page.evaluate(()=>new Promise(requestAnimationFrame));expect(await original.evaluate(e=>e.isConnected)).toBe(true);await expect(connect).toBeFocused();expect(reads).toBe(1);
 }finally{release();}
});

test('disposing the real Organization controller cancels pending reads exactly once',async({page})=>{
 await page.goto('/#help');
 const result=await page.evaluate(async()=>{
  const {organizationsWorkspace}=await import('/organizations-workspace.js'),root=document.createElement('section');document.body.append(root);let canceled=0,writes=0;
  const api=(path,body,options={})=>{
   if(body!==undefined){writes++;return Promise.resolve({});}
   return new Promise((resolve,reject)=>options.signal.addEventListener('abort',()=>{canceled++;reject(new DOMException('Canceled fixture read','AbortError'));},{once:true}));
  };
  const controller=organizationsWorkspace(root,api);controller.dispose();controller.dispose();await Promise.resolve();await Promise.resolve();root.remove();return {canceled,writes};
 });
 expect(result).toEqual({canceled:1,writes:0});
});
