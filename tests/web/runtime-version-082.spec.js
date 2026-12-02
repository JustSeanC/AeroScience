import {test,expect} from '@playwright/test';

test('sidebar identifies the actual engine build rather than a literal application version',async({page,request})=>{
 const build=await(await request.get('/api/build')).json();
 await page.goto('/#home');await expect(page.locator('#runtime-version')).toHaveText(build.version);
});

test('a different runtime identity is displayed safely and an unknown version is not invented',async({page})=>{
 let version='9.4.2-development';
 await page.route('**/api/build',async route=>{const response=await route.fetch(),build=await response.json();await route.fulfill({response,json:{...build,version}});});
 await page.goto('/#home');await expect(page.locator('#runtime-version')).toHaveText(version);
 version=null;await page.reload();await expect(page.locator('#runtime-version')).toHaveText('Unknown');
});
