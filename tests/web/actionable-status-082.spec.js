import {test,expect} from '@playwright/test';

test('Help starts with four actions and current bundled simulator/source guidance without sending commands',async({page})=>{
 const writes=[],external=[];page.on('request',r=>{const u=new URL(r.url());if(!['localhost','127.0.0.1'].includes(u.hostname))external.push(u.href);if(r.method()!=='GET'&&u.pathname!=='/api/session')writes.push(u.pathname);});await page.route(/^https:\/\//,r=>r.abort());
 await page.goto('/#help');await expect(page.locator('.help-quick-start li')).toHaveCount(4);await expect(page.locator('.help-quick-start')).toContainText('MSFS 2024 or X-Plane 12');
 await expect(page.locator('.help-quick-start')).toContainText('Science Collection separately');await expect(page.locator('.help-guide')).toContainText('Pilot workflow and scientific sources');
 await expect(page.locator('.help-guide')).toContainText('A draft does not authorize delivery');await expect(page.locator('.help-guide')).toContainText('modeled footprint or flight track is not measured coverage');expect(writes).toEqual([]);expect(external).toEqual([]);
});

test('unselected Missions gives one discovery path while preparation still displays actual saved requirements',async({page,request})=>{
 const origin='http://127.0.0.1:5080',session=await(await request.post('/api/session',{data:{},headers:{Origin:origin}})).json();
 expect((await request.post('/api/mission-selection',{data:{planId:null},headers:{Origin:origin,'X-AeroScience-CSRF':session.csrf}})).ok()).toBe(true);
 await page.goto('/#missions');await expect(page.locator('#missions-catalog > article')).toHaveCount(6);await expect(page.locator('.missions-selection')).toBeHidden();
 await expect(page.locator('#missions-catalog .mission-boundary')).toHaveCount(0);await expect(page.getByRole('navigation',{name:'Missions sections',exact:true}).getByRole('link',{name:'Flight Planner',exact:true})).toBeVisible();
 const starter=page.getByRole('article',{name:'Vertical Atmospheric Profile starter',exact:true});await starter.getByRole('button',{name:'Fly Now',exact:true}).click();
 await expect(page.locator('#mission-preparation')).toBeVisible();await expect(page.locator('#mission-preparation')).toContainText('card revision');
 const state=await(await request.get('/api/state')).json();expect(state.activeMission).toBeNull();expect(state.selectedPlanId).toBeTruthy();
 expect((await request.post('/api/mission-selection',{data:{planId:null},headers:{Origin:origin,'X-AeroScience-CSRF':session.csrf}})).ok()).toBe(true);
});

test('the real flight presenter uses the actual simulator origin and keeps armed, paused and recording distinct',async({page})=>{
 // A bare document mounts the original presenter without an app/provider/recorder.
 // Inputs are declared synthetic fixtures, not captured simulator observations.
 await page.route('**/fixture-082-science.html',route=>route.fulfill({contentType:'text/html',body:`<!doctype html><html lang="en"><title>Synthetic flight presenter fixture</title><main id="fixture"></main><script type="module">
 import {scienceJourney} from '/science-journey.js';
 let calls=0;const journey=scienceJourney(document.getElementById('fixture'),async()=>{calls++;throw Error('Read-only fixture must not request a command or data.');});
 window.applyFixture=(source,phase,paused=false,triggerKinds=[])=>{
  const now=new Date().toISOString(),mission={id:'synthetic-flight-'+source,name:'Synthetic source fixture',startedUtc:new Date(Date.now()-10000).toISOString(),sampleCount:1,source:'simulator',simulatorOrigin:{version:1,simulatorId:source}};
  const snapshot={activeMission:mission,connection:{state:'connected',source:'simulator',origin:mission.simulatorOrigin},telemetry:{timestampUtc:now,isValid:true,isPaused:paused,aircraft:'Synthetic aircraft'},research:{instruments:[{instrumentId:'ambient-temperature',enabled:true}]}};
  const before=JSON.stringify(snapshot),session=phase==='armed'?null:{id:'synthetic-session',sequence:1};
  const intelligence={version:1,generatedUtc:now,flight:snapshot,collection:{state:{missionId:mission.id,phase,authority:'automatic',manualAutomationHold:false,currentSessionId:session?.id||null},currentSession:session,actions:[]},retainedScience:{missionId:mission.id,originalObservations:0,derivedObservations:0,remoteProducts:0},triggers:triggerKinds.map(kind=>({status:'Configured',trigger:{action:'startData',kind}}))};
  journey.update(snapshot);window.dispatchEvent(new CustomEvent('aeroscience-intelligence',{detail:intelligence}));return {unchanged:before===JSON.stringify(snapshot),calls};
 };
 </script></html>`}));
 await page.goto('/fixture-082-science.html');await page.waitForFunction(()=>typeof window.applyFixture==='function');const root=page.locator('#science-journey');
 for(const [source,name]of [['xplane12','X-Plane 12'],['msfs2024','Microsoft Flight Simulator 2024']]){
  expect(await page.evaluate(source=>window.applyFixture(source,'armed'),source)).toEqual({unchanged:true,calls:0});
  await expect(root.locator('[data-flight-source]')).toContainText(name);await expect(root.locator('[data-flight-connection]')).toHaveText('Simulator connected · current telemetry');await expect(root).toHaveAttribute('data-recording','active');await expect(root).toHaveAttribute('data-science','armed');
  await expect(root).toContainText('No automatic Start is configured');
  for(const[kind,condition]of [['waypoint','a waypoint crossing'],['directionalGate','a directional gate crossing'],['areaEntry','entry into a survey region'],['areaExit','exit from a survey region']]){
   expect(await page.evaluate(({source,kind})=>window.applyFixture(source,'armed',false,[kind]),{source,kind})).toEqual({unchanged:true,calls:0});await expect(root).toContainText('waiting for '+condition);await expect(root).toHaveAttribute('data-science','armed');await expect(root).toHaveAttribute('data-recording','active');
  }
  await page.evaluate(source=>window.applyFixture(source,'paused'),source);await expect(root).toHaveAttribute('data-science','paused');await expect(root).toHaveAttribute('data-recording','active');
  expect(await page.evaluate(source=>window.applyFixture(source,'collecting',true),source)).toEqual({unchanged:true,calls:0});await expect(root).toContainText('Simulator is paused.');await expect(root).toHaveAttribute('data-science','unavailable');await expect(root).toHaveAttribute('data-recording','active');
 }
});
