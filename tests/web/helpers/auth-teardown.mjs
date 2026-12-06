import {rmSync} from 'node:fs';
export default function teardown(config){rmSync(config.projects[0].use.storageState,{force:true});}
