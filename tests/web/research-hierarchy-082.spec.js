import {test,expect} from '@playwright/test';

test('My Research separates investigation entry, template tools and custom authoring while preserving the draft',async({page})=>{
 const writes=[];page.on('request',r=>{if(r.method()==='POST'&&new URL(r.url()).pathname!=='/api/session')writes.push(new URL(r.url()).pathname);});
 await page.goto('/#my-research');await expect(page.locator('#my-templates')).toBeVisible();
 await expect(page.getByRole('navigation',{name:'My Research sections',exact:true}).getByRole('link',{name:'Explore experiments',exact:true})).toHaveAttribute('href','#missions');
 await expect(page.locator('#research-starters')).not.toBeVisible();
 const sections=page.getByRole('navigation',{name:'My Research sections',exact:true});await sections.getByRole('link',{name:'Custom test cards',exact:true}).click();
 await expect(page.locator('#personal-authoring > h2')).toBeFocused();await page.getByRole('button',{name:'Create Custom Test Card',exact:true}).click();
 const name=page.getByLabel('Test card name',{exact:true});await name.fill('Keep this unsaved procedure');
 await sections.getByRole('link',{name:'My Templates',exact:true}).click();await expect(page.locator('#my-templates > h2')).toBeFocused();await expect(name).toHaveValue('Keep this unsaved procedure');
 await page.getByRole('button',{name:'Create Template',exact:true}).click();await expect(name).toBeFocused();await expect(name).toHaveValue('Keep this unsaved procedure');
 expect(writes).toEqual([]);
});

test('the legacy template link reaches actual reusable tools with keyboard focus and original query values',async({page})=>{
 await page.goto('/#missions/templates?keep=original&future=a%3Fb');await expect(page.locator('#my-templates > h2')).toBeFocused();
 const query=new URLSearchParams(new URL(page.url()).hash.split('?')[1]);expect(query.get('keep')).toBe('original');expect(query.get('future')).toBe('a?b');expect(query.get('section')).toBe('templates');
 await expect(page.getByRole('button',{name:'Import Template',exact:true})).toBeVisible();
});
