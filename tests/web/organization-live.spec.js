import {test,expect,request} from '@playwright/test';
import AxeBuilder from '@axe-core/playwright';
import {localeBundle} from '../../scripts/build/build-locales.mjs';
import {createTranslator} from '../../src/AeroScience.Engine/wwwroot/i18n-format.js';
import {spawn,execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {mkdtempSync,writeFileSync,rmSync,mkdirSync} from 'node:fs';
import {randomBytes,randomUUID} from 'node:crypto';
import {join,resolve} from 'node:path';
import {tmpdir} from 'node:os';
const run=promisify(execFile),origin='http://127.0.0.1:5203',password='ResearchOnly!2026Flight';
test.use({baseURL:origin,storageState:{cookies:[],origins:[]}});
test.skip(!process.env.AEROSCIENCE_ORG_TEST_DATABASE,'Real isolated PostgreSQL is required; no simulated organization endpoints.');
let directory,database,secret,children=[],engines=[],contexts=[],logs='';
async function databaseCommand(action){await run(process.env.DOTNET||'dotnet',[resolve('artifacts/browser-test-host/AeroScience.TestHost.dll'),'--organization-database',action,database],{timeout:20000});}
async function boot(executable,environment,url){const process=spawn(globalThis.process.env.DOTNET||'dotnet',[resolve(executable)],{env:{...globalThis.process.env,...environment},stdio:['ignore','pipe','pipe']});children.push(process);for(const stream of [process.stdout,process.stderr])stream.on('data',d=>logs=(logs+d).slice(-64000));await expect.poll(async()=>{try{return(await fetch(url+'/api/health')).ok;}catch{return false;}},{timeout:20000}).toBeTruthy();return process;}
async function orgApi(page,path,data,method=data?'POST':'GET'){const session=await(await page.request.get(origin+'/api/session')).json();const response=await page.request.fetch(origin+'/api'+path,{method,headers:{Origin:origin,'X-AeroScience-Organization-CSRF':session.csrf},...(data?{data}:{})});expect(response.ok(),await response.text()).toBe(true);return response.json();}
async function engine(port){const address='http://127.0.0.1:'+port,root=join(directory,'engine-'+port);await boot('artifacts/browser-test-host/AeroScience.TestHost.dll',{ASPNETCORE_ENVIRONMENT:'Testing',AeroScience__OrganizationLoopbackDevelopment:'true',AeroScience__DataDirectory:root,AeroScience__Port:String(port),AeroScience__SamplingIntervalMs:'1000'},address);const client=await request.newContext({baseURL:address});const session=await client.post('/api/session',{data:{},headers:{Origin:address}});expect(session.ok()).toBe(true);const csrf=(await session.json()).csrf;
 const api=async(path,data)=>{const response=await client.fetch('/api'+path,{method:data?'POST':'GET',headers:{Origin:address,'X-AeroScience-CSRF':csrf},...(data?{data}:{})});expect(response.ok(),await response.text()).toBe(true);return response.json();};const value={address,client,api};engines.push(value);return value;}
async function pilot(admin,browser,name){const invitation=await orgApi(admin,'/organization/members/invitations',{version:1,requestId:randomUUID(),expiresHours:1});const identity=await orgApi(admin,'/public/organization');const context=await browser.newContext({storageState:{cookies:[],origins:[]}});contexts.push(context);const page=await context.newPage();await orgApi(page,'/enrollment',{version:1,organizationId:identity.id,userName:name,password,invitation:new URL(invitation.link).hash.slice(6),statement:'Synthetic live-flight fixture',confirmOrganization:true});await orgApi(page,'/sign-in',{userName:name,password});return page;}
async function connect(e,pilot,useUi=false){const review=await e.api('/organizations/review',{address:origin});const pending=await e.api('/organizations/begin',{reviewId:review.reviewId,organizationId:review.organization.id,confirm:true,permission:'shareLiveFlight'});
 if(useUi){await pilot.goto(pending.approvalUrl);await expect(pilot.locator('#workspace')).toContainText(pending.userCode);await pilot.getByRole('checkbox',{name:'The code matches the request I started in AeroScience.',exact:true}).check();await pilot.getByRole('checkbox',{name:/I authorize viewing shared current flights/}).check();await pilot.getByRole('button',{name:'Allow Desktop Connection',exact:true}).click();await expect(pilot.getByRole('heading',{name:'Connection Approved',exact:true})).toBeVisible();}
 else await orgApi(pilot,'/connection/approval',{id:pending.pendingId,organizationId:pending.organization.id,approve:true,confirmCode:true,confirmLiveSharing:true});
 const connected=await e.api('/organizations/finish',{pendingId:pending.pendingId});expect(connected.status).toBe('connected');return connected.connection.id;}
async function flight(e,latitude=40,longitude=-75){await e.api('/testing/operating/input',{latitude,longitude,altitudeMslFeet:3000,researchAtmosphere:true});await expect.poll(async()=>(await e.api('/state')).telemetry?.latitude).toBe(latitude);return e.api('/missions',{name:'PRIVATE LOCAL NAME — NOT SHARED',mode:'universal',armScience:false});}
async function share(e,id,name){const p=await e.api(`/organizations/${id}/live/preview`);return e.api('/organizations/live/start',{connectionId:id,flightId:p.flightId,expectedPolicyRevision:p.policy.revision,displayLabel:name,confirmAllActiveMembers:true});}
test.beforeEach(async({page})=>{directory=mkdtempSync(join(tmpdir(),'aeroscience-p27-process-'));database='aeroscience_p13_'+randomUUID().replaceAll('-','');secret=randomBytes(32).toString('hex');children=[];engines=[];contexts=[];logs='';const file=join(directory,'bootstrap');writeFileSync(file,secret,{mode:0o600});await databaseCommand('create');await boot('artifacts/organization-test-host/AeroScience.Organization.dll',{ASPNETCORE_ENVIRONMENT:'Development',Organization__LocalDevelopment:'true',Organization__PublicOrigin:origin,Organization__ConnectionString:process.env.AEROSCIENCE_ORG_TEST_DATABASE+';Database='+database,Organization__BootstrapSecretFile:file,Logging__LogLevel__Default:'Warning'},origin);await orgApi(page,'/bootstrap',{secret,organizationName:'P27 Shared Research',description:'Synthetic local validation only',userName:'administrator',password});await orgApi(page,'/sign-in',{userName:'administrator',password});});
test.afterEach(async({},info)=>{if(info.status!==info.expectedStatus)await info.attach('p27-process-diagnostics.log',{body:logs,contentType:'text/plain'});for(const e of engines)await e.client.dispose();for(const c of contexts)await c.close();for(const p of children.reverse())if(p.exitCode===null&&p.signalCode===null){const stopped=new Promise(r=>p.once('exit',r));p.kill('SIGKILL');await stopped;}await databaseCommand('drop');rmSync(directory,{recursive:true,force:true});});

test('two real desktop Engines explicitly share independent flights with a third active member and stop without ending recording',async({page,browser})=>{
 const a=await pilot(page,browser,'pilot-a'),b=await pilot(page,browser,'pilot-b'),watcher=await pilot(page,browser,'watcher');
 const [ea,eb]=await Promise.all([engine(5204),engine(5205)]);const ca=await connect(ea,a,true),cb=await connect(eb,b);const [fa,fb]=await Promise.all([flight(ea,40,-75),flight(eb,42,-71)]);
 expect((await orgApi(watcher,'/membership/live')).flights).toEqual([]);await watcher.goto('/#control');await watcher.getByRole('button',{name:'Live Flights',exact:true}).click();await expect(watcher.locator('#workspace')).toContainText('Nobody is sharing');
 await share(ea,ca,'Aircraft Alpha');await share(eb,cb,'Aircraft Bravo');await expect.poll(async()=>(await orgApi(watcher,'/membership/live')).flights.filter(f=>f.current?.latitude!==null&&f.current?.latitude!==undefined).length,{timeout:10000}).toBe(2);
 await watcher.getByRole('button',{name:'Refresh Live Flights',exact:true}).click();await expect(watcher.getByRole('button',{name:'Aircraft Alpha',exact:true})).toBeVisible();await expect(watcher.getByRole('button',{name:'Aircraft Bravo',exact:true})).toBeVisible();await expect(watcher.locator('.leaflet-interactive')).toHaveCount(2);await watcher.getByRole('button',{name:'Aircraft Alpha',exact:true}).click();const details=watcher.getByRole('region',{name:'Selected shared flight',exact:true});await expect(details).toContainText('Flight duration at last source update:');await expect(details).toContainText('feet MSL');await expect(details).toContainText('knots IAS');await expect(details).toContainText('Synthetic simulator fixture');await expect(details).not.toContainText('PRIVATE LOCAL NAME');await expect(watcher.getByRole('button',{name:'Save Live Monitoring Policy',exact:true})).toHaveCount(0);
 await ea.api(`/organizations/${ca}/live/stop`,{});await watcher.getByRole('button',{name:'Refresh Live Flights',exact:true}).click();await expect(watcher.getByRole('button',{name:'Aircraft Alpha',exact:true})).toHaveCount(0);expect((await ea.api('/state')).activeMission.id).toBe(fa.id);expect((await eb.api('/state')).activeMission.id).toBe(fb.id);await eb.api(`/missions/${fb.id}/end`,{});await expect.poll(async()=>(await orgApi(watcher,'/membership/live')).flights.length,{timeout:10000}).toBe(0);
 expect(logs).not.toContain(secret);expect(logs).not.toContain('latitude');
});

test('actual pilot sharing preview requires consent and live dashboard works with keyboard on narrow screens',async({page,browser})=>{
 const pilotPage=await pilot(page,browser,'keyboard-pilot'),e=await engine(5204),connection=await connect(e,pilotPage);const recorded=await flight(e);const context=await browser.newContext({storageState:await e.client.storageState()});contexts.push(context);const desktop=await context.newPage();await desktop.goto(e.address+'/#organizations');const org=desktop.locator('#research-organizations');await expect(org).toBeVisible();await org.getByRole('button',{name:'Share Live Flight',exact:true}).click();await expect(org).toContainText('ALL active organization members');await expect(org).toContainText('No private notes');await expect(org).toContainText('Browser authorization expires');await expect(org).toContainText('no shared track or replay is stored');await expect(org.getByRole('button',{name:'Start Sharing',exact:true})).toBeDisabled();await org.getByLabel('Public flight label',{exact:true}).fill('Keyboard research flight');await org.getByRole('checkbox',{name:/I agree to share this flight/}).check();await org.getByRole('button',{name:'Start Sharing',exact:true}).click();await expect.poll(async()=>(await e.api('/organizations/live/status')).find(s=>s.connectionId===connection)?.status).toBe('Sharing');const status=(await e.api('/organizations/live/status')).find(s=>s.connectionId===connection);expect(Number.isFinite(Date.parse(status.consentExpiresUtc))).toBe(true);await expect(org).toContainText('Sharing consent expires');
 await pilotPage.goto('/#control');const live=pilotPage.getByRole('button',{name:'Live Flights',exact:true});await live.focus();await pilotPage.keyboard.press('Enter');await pilotPage.setViewportSize({width:390,height:844});await expect(pilotPage.getByRole('heading',{name:'Live Flights',exact:true})).toBeVisible();await expect.poll(async()=>(await orgApi(pilotPage,'/membership/live')).flights.filter(f=>f.current).length,{timeout:10000}).toBe(1);await pilotPage.getByRole('button',{name:'Refresh Live Flights',exact:true}).click();const select=pilotPage.getByRole('button',{name:'Keyboard research flight',exact:true});await select.focus();await pilotPage.keyboard.press('Enter');await expect(pilotPage.getByRole('region',{name:'Selected shared flight',exact:true})).toContainText('No current organizational card status shared');expect(await pilotPage.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);expect((await new AxeBuilder({page:pilotPage}).include('#workspace').analyze()).violations).toEqual([]);
 let releaseStop,stopEntered;const stopHeld=new Promise(r=>releaseStop=r),stopReady=new Promise(r=>stopEntered=r);
 await desktop.route('**/api/organizations/*/live/stop',async route=>{stopEntered();await stopHeld;await route.continue();});
 const stopped=desktop.waitForResponse(response=>response.url().endsWith(`/api/organizations/${connection}/live/stop`)&&response.request().method()==='POST');
 await org.getByRole('button',{name:'Stop Sharing',exact:true}).click();await stopReady;
 try{
  // A click is not a server receipt. Keep the exact disappearance assertion at
  // the authoritative boundary, even when the stop request is deliberately held.
  expect((await orgApi(pilotPage,'/membership/live')).flights).toHaveLength(1);
 }finally{releaseStop();}
 const receipt=await stopped;expect(receipt.ok(),await receipt.text()).toBe(true);expect((await receipt.json()).status).toBe('Stopped');
 expect((await orgApi(pilotPage,'/membership/live')).flights).toEqual([]);expect((await e.api('/state')).activeMission.id).toBe(recorded.id);
});

test('administrator live policy revokes existing positions and member dashboards clear unavailable data',async({page,browser})=>{
 const pilotPage=await pilot(page,browser,'policy-pilot'),e=await engine(5204),connection=await connect(e,pilotPage);await flight(e);await share(e,connection,'Sensitive research');await expect.poll(async()=>(await orgApi(pilotPage,'/membership/live')).flights.filter(f=>f.current).length,{timeout:10000}).toBe(1);
 await page.goto('/#control');await page.getByRole('button',{name:'Live Flights',exact:true}).click();await page.getByRole('checkbox',{name:'Enable organization Live Flights',exact:true}).uncheck();await page.getByRole('button',{name:'Save Live Monitoring Policy',exact:true}).click();await expect(page.locator('#workspace')).toContainText('Live monitoring is disabled');expect((await orgApi(pilotPage,'/membership/live')).flights).toEqual([]);
 await pilotPage.goto('/#control');await pilotPage.getByRole('button',{name:'Live Flights',exact:true}).click();await expect(pilotPage.locator('#workspace')).toContainText('Live monitoring is disabled');await pilotPage.route('**/api/membership/live',route=>route.abort('failed'));await pilotPage.getByRole('button',{name:'Refresh Live Flights',exact:true}).click();await expect(pilotPage.locator('#workspace')).toContainText('Saved positions are cleared');await expect(pilotPage.locator('.leaflet-interactive')).toHaveCount(0);
});

test('a stalled viewer request cannot retain expired positions in the map or selected-flight details',async({page,browser})=>{
 const pilotPage=await pilot(page,browser,'expiry-pilot'),e=await engine(5204),connection=await connect(e,pilotPage);await flight(e);await share(e,connection,'Expiry check');await expect.poll(async()=>(await orgApi(pilotPage,'/membership/live')).flights.filter(f=>f.current).length,{timeout:10000}).toBe(1);
 await pilotPage.clock.install({time:new Date()});await pilotPage.goto('/#control');await pilotPage.getByRole('button',{name:'Live Flights',exact:true}).click();await pilotPage.getByRole('button',{name:'Expiry check',exact:true}).click();const detail=pilotPage.getByRole('region',{name:'Selected shared flight',exact:true});await expect(detail).toContainText('Position:');
 let release,captured;const held=new Promise(resolve=>release=resolve),ready=new Promise(resolve=>captured=resolve);
 await pilotPage.route('**/api/membership/live',async route=>{
  const response=await route.fetch(),body=await response.body();
  expect(JSON.parse(body.toString()).flights.some(f=>f.current?.latitude!==null&&f.current?.latitude!==undefined)).toBe(true);
  captured();await held;await route.fulfill({response,body});
 });
 try{
  await pilotPage.getByRole('button',{name:'Refresh Live Flights',exact:true}).click();await ready;
  await pilotPage.clock.fastForward(31000);await expect(pilotPage.locator('.leaflet-interactive')).toHaveCount(0);
  await expect(detail).toContainText('No fresh position available');await expect(detail).toContainText('Flight duration at last source update: Unavailable');await expect(detail).not.toContainText('40.00000');
  const delivered=pilotPage.waitForEvent('requestfinished',r=>r.url().endsWith('/api/membership/live'));release();await delivered;
  await pilotPage.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve))));
  await expect(pilotPage.locator('.leaflet-interactive')).toHaveCount(0);await expect(detail).not.toContainText('Position:');
 }finally{release();}
});

// Synthetic role projection validates discoverability, not server authorization.
// Actual role/grant enforcement remains in the server/relay tests above and .NET.
test('P06 portal task links follow supported roles, inactive membership and keyboard single navigation',async({page})=>{
 await page.goto('/#control');await expect(page.getByRole('heading',{name:'Organization Overview',exact:true})).toBeVisible();
 for(const role of ['Administrator','Manager','Reviewer','Pilot']){
  await page.evaluate(async role=>{document.getElementById('role-fixture')?.remove();const root=document.createElement('section');root.id='role-fixture';document.querySelector('main').append(root);window.p06NavigationCount=0;const action=()=>window.p06NavigationCount++;const {organizationPortalNavigation}=await import('/organization-portal-nav.js');organizationPortalNavigation(root,{user:{roles:[role]},membershipState:'active'},{research:action,reviews:action,programs:action,live:action,events:action,notifications:action});},role);
  const root=page.locator('#role-fixture');await expect(root.getByRole('link',{name:'Notification settings',exact:true})).toHaveCount(role==='Administrator'?1:0);await expect(root.getByRole('link',{name:'Manage programs',exact:true})).toHaveCount(['Administrator','Manager'].includes(role)?1:0);await expect(root.getByRole('link',{name:'Review received evidence',exact:true})).toHaveCount(role==='Pilot'?0:1);
  await root.getByRole('link',{name:'Live monitoring',exact:true}).focus();await page.keyboard.press('Enter');expect(await page.evaluate(()=>window.p06NavigationCount)).toBe(1);
 }
 for(const session of [null,{user:{roles:['Administrator']},membershipState:'suspended'},{user:{roles:['Administrator']},membershipState:'active',accountSecurityRequired:true}]){
  await page.evaluate(async session=>{const root=document.getElementById('role-fixture');root.replaceChildren();(await import('/organization-portal-nav.js')).organizationPortalNavigation(root,session,{});},session);await expect(page.locator('#role-fixture').getByRole('navigation')).toHaveCount(0);
 }
});

test('P06 portal shares Auto/manual appearance and French candidate language, accessible help and zero settings writes',async({page})=>{
 const writes=[];page.on('request',r=>{if(r.method()!=='GET'&&new URL(r.url()).pathname.startsWith('/api/'))writes.push(new URL(r.url()).pathname);});
 await page.goto('/#control');await expect(page.getByRole('heading',{name:'Organization Overview',exact:true})).toBeVisible();const appearance=page.locator('#appearance');await appearance.locator('summary').click();const theme=appearance.getByLabel('Theme',{exact:true}),language=appearance.getByLabel('Language',{exact:true});
 await theme.selectOption('auto');
 for(const mode of ['light','dark']){
  await page.emulateMedia({colorScheme:mode,reducedMotion:'reduce'});await expect(page.locator('html')).toHaveAttribute('data-resolved-theme',mode);await appearance.evaluate(e=>e.open=false);
  for(const width of [1440,768,390]){
   await page.setViewportSize({width,height:1000});await page.locator('html').evaluate(e=>e.style.fontSize='');await expect(page.locator('html')).toHaveCSS('font-size','16px');
   if(process.env.AEROSCIENCE_P06_SCREENSHOTS==='1'&&width!==768){mkdirSync('docs/roadmap/images/v080-p06',{recursive:true});await page.evaluate(()=>{document.getElementById('p06-capture-label')?.remove();const p=document.createElement('p');p.id='p06-capture-label';p.textContent='P06 browser validation — isolated synthetic organization; not installed Windows/MSFS acceptance.';document.getElementById('workspace').prepend(p);});await page.screenshot({path:`docs/roadmap/images/v080-p06/portal-browser-synthetic-${mode}-${width}.png`,fullPage:true});}
   const original=await page.locator('html').evaluate(e=>parseFloat(getComputedStyle(e).fontSize));await page.locator('html').evaluate(e=>e.style.fontSize='200%');await expect(page.locator('html')).toHaveCSS('font-size',`${original*2}px`);expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1)).toBe(true);expect((await new AxeBuilder({page}).include('#workspace').analyze()).violations).toEqual([]);
  }
 }
 await page.locator('html').evaluate(e=>e.style.fontSize='');await appearance.evaluate(e=>e.open=true);await theme.selectOption('light');await page.emulateMedia({colorScheme:'dark'});await expect(page.locator('html')).toHaveAttribute('data-resolved-theme','light');await language.selectOption('fr-FR');const t=createTranslator(localeBundle(),'fr-FR').text;await expect(appearance).toContainText(t('localization.candidateNotice'));await expect(page.locator('html')).toHaveAttribute('lang','fr-FR');await page.reload();await expect(page.locator('html')).toHaveAttribute('data-theme','light');await expect(page.locator('html')).toHaveAttribute('data-requested-locale','fr-FR');
 const help=page.locator('#workspace [data-help-group="assignments"]');await help.locator('summary').focus();await page.keyboard.press('Enter');await expect(help).toHaveAttribute('open','');const popupPromise=page.waitForEvent('popup');await help.getByRole('link',{name:t('contextHelp.guide'),exact:true}).click();const popup=await popupPromise;await expect(popup.getByRole('heading',{name:t('html.organizationhelp.textResearchCollaborationHelp'),exact:true})).toBeVisible();await expect(popup.locator('main')).toContainText(t('contextHelp.provenance.body'));await popup.close();expect(writes).toEqual([]);
});
