// Read-only source census for the v0.8.2 information review. A source reference
// is not proof of rendered coverage, human translation review or simulator acceptance.
import fs from 'node:fs';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {parse} from 'acorn';
import {audit as displayAudit,surface} from './audit-localization.mjs';

const roots=['src/AeroScience.Engine/wwwroot','src/AeroScience.Organization/wwwroot','src/AeroScience.Desktop','msfs-toolbar/PackageSources/html_ui/InGamePanels/AeroScience'];
const skip=/\/(?:vendor|geography|help|i18n|bin|obj|artifacts)\//;
function files(folder){return fs.readdirSync(folder,{withFileTypes:true}).flatMap(e=>{const file=folder+'/'+e.name;return skip.test(file)?[]:e.isDirectory()?files(file):/\.(js|html|cs)$/.test(file)?[file]:[];});}
const sources=roots.flatMap(files).sort().map(file=>({file,source:fs.readFileSync(file,'utf8').replace(/\r\n/g,'\n')}));
const en=JSON.parse(fs.readFileSync(roots[0]+'/i18n/locales/en-US.json','utf8'));
const baseline=JSON.parse(fs.readFileSync('docs/roadmap/v0.8.2-information-audit.json','utf8')).usages;
const known=new Map(baseline.filter(r=>r.key).map(r=>[r.file+'|'+r.key,r]));
const terms=/(?:offline|local[- ]first|no cloud|no account|stay(?:s)? local|not uploaded|does not (?:upload|share|record)|joining|historical|provenance|privacy|scientific limitations)/i;
const keys=Object.entries(en.messages).filter(([,text])=>typeof text==='string'&&terms.test(text));
const findings=[],seen=new Set();
function add(file,source,start,kind,key,title,excerpt){
 const id=[file,start,kind,key].join('|');if(seen.has(id))return;seen.add(id);
 const prior=known.get(file+'|'+key),text=typeof en.messages[key]==='string'?en.messages[key]:title||'';
 let classification=prior?.classification||'Retain',rationale=prior?.rationale,treatment=prior?.treatment;
 if(!rationale){
  rationale=kind==='scientificNotice'?'Conditional operational/scientific finding: preserve its actual reason, consequence and next action.':kind==='disclosure'||kind==='details-construction'||kind==='static-details'?'Functional/evidence container: source inspection retains controls, original identities, source metadata or diagnostics; a disclosure is not assumed to be redundant prose.':/help|context/i.test(file)?'Centralized guidance or contextual interpretation at the point of need.':/windows\./.test(key||'')?'Native setup/Settings/source-picker text qualifies the actual permission, source or configuration being reviewed.':/\{\w+\}/.test(text)?'Parameterized result/source/permission context; retain original values, dates, identities, bounds and scope.':'Source- or action-specific capability, quality, privacy, availability or interpretation context; not a general cloud/account slogan.';
  treatment='Retained at this use; preserve evidence, authorization and meaningful scientific/operational limits. General product explanations were removed or centralized at the explicitly classified baseline uses.';
 }
 if(kind==='static-copy'&&/<footer\b/.test(excerpt||'')){rationale='Product identity footer; the repeated local-first/no-cloud slogan was removed at its baseline use.';treatment='Retained product identity; no operational disclaimer added.';}
 if(/^native\.(?:static\.northUpGold|routeSynchronizedOrderedWaypoints)/.test(key||'')){
  classification='Simplify';rationale='Retain the actual route count, track bound and projection/geography limits; repeated generic no-action/no-network prose is unnecessary.';treatment='Shortened native map legend/status and matching English fallbacks; no protocol, map, source or control behavior changed.';
 }
 if(key==='ui.organizationSetup.messageAPilotOpensMyResearchOrganizations'){
  classification='Simplify';rationale='The setup instructions must point to the independent Organizations workspace.';treatment='Updated the navigation instruction; retained explicit server review and browser-code approval.';
 }
 findings.push({file,line:source.slice(0,start).split('\n').length,column:start-source.lastIndexOf('\n',start)-1,surface:surface(file),kind,key:key||null,title:title||text||null,classification,rationale,treatment,sourceExcerpt:excerpt?.slice(0,900)||source.slice(Math.max(0,start-70),start+240)});
}
function titleKey(n){if(!n?.type)return null;if(n.type==='CallExpression'&&['localizedCopy','textForUI','t','message'].includes(n.callee.name)&&typeof n.arguments[0]?.value==='string')return n.arguments[0].value;return null;}
for(const {file,source}of sources){
 if(file.endsWith('.js')){
  const ast=parse(source,{ecmaVersion:'latest',sourceType:'module'});
  function walk(n){if(!n?.type)return;if(n.type==='CallExpression'){
   const name=n.callee.name||n.callee.property?.name;
   if(['informationDetails','disclosure','scientificNotice','contextualHelp'].includes(name)){
    const key=titleKey(n.arguments[1]);add(file,source,n.start,name,key,en.messages[key],source.slice(n.start,n.end));
   }else if(['node','text','el'].includes(name)&&n.arguments[0]?.value==='p'&&/(intro(?:duction)?|subtitle|no.*(?:saved|connected|found|match|available|retained|results)|message(?:Loading|Checking|Unable|Unavailable|Waiting|Reading)|privacy|About|sourceSummary)/i.test(titleKey(n.arguments[1])||'')){const key=titleKey(n.arguments[1]);add(file,source,n.start,'intro-empty-status',key,en.messages[key]);}
   else if(name==='status')add(file,source,n.start,'status-construction',null,'Authoritative status slot');
   else if(['node','text','el','createElement'].includes(name)&&n.arguments[0]?.value==='details')add(file,source,n.start,'details-construction',null,null);
  }for(const [key,value]of Object.entries(n))if(!['start','end'].includes(key)){if(Array.isArray(value))value.forEach(walk);else if(value&&typeof value==='object')walk(value);}}
  walk(ast);
 }else if(file.endsWith('.html')){
  for(const match of source.matchAll(/<details\b[^>]*>[\s\S]*?<summary\b([^>]*)>([\s\S]*?)<\/summary>/g)){
   const key=/data-(?:native-)?i18n="([^"]+)"/.exec(match[1])?.[1];add(file,source,match.index,'static-details',key,en.messages[key]||match[2].replace(/<[^>]*>/g,''),match[0]);
  }
  for(const match of source.matchAll(/<(p|footer)\b([^>]*)>([\s\S]*?)<\/\1>/g)){
   const key=/data-(?:native-)?i18n="([^"]+)"/.exec(match[2])?.[1],text=en.messages[key]||match[3].replace(/<[^>]*>/g,'');
   if(match[1]==='footer'||/subtitle|notice|source-notice/.test(match[2])||terms.test(text))add(file,source,match.index,'static-copy',key,text,match[0]);
  }
 }
 for(const [key,text]of keys){
  // Both quoted JS/C# references and HTML bindings are source consumers.
  const pattern=new RegExp('["\']'+key.replace(/[.*+?^${}()|[\]\\]/g,'\\$&')+'["\']','g');
  for(const match of source.matchAll(pattern))add(file,source,match.index,'catalog-consumer',key,text);
 }
}
for(const row of displayAudit().rows)if(['presentation','review-presentation'].includes(row.decision)&&row.text.length>65&&terms.test(row.text)){
 const source=sources.find(s=>s.file===row.file)?.source;if(source)add(row.file,source,row.start,'literal-display',null,row.text,source.slice(Math.max(0,row.start-70),row.end+100));
}
const sorted=findings.sort((a,b)=>a.file.localeCompare(b.file)||a.line-b.line||a.column-b.column||a.kind.localeCompare(b.kind));
const counts=field=>Object.fromEntries([...new Set(sorted.map(f=>f[field]))].sort().map(k=>[k,sorted.filter(f=>f[field]===k).length]));
const report={version:1,baseline:'917a8545569b28444042e1296be0cc970389a566',catalogVersion:en.version,reviewBasis:'Engineering source inspection and explicit baseline treatments. Occurrences include containers, fallbacks and catalog consumers, not unique rendered panels. This is not a human translation review or installed acceptance.',sourceDigest:createHash('sha256').update(sources.map(s=>s.file+'\0'+s.source).join('\0')).digest('hex'),scannedFiles:sources.length,informationalKeyCandidates:keys.length,candidatesWithoutLiteralConsumer:keys.filter(([key])=>!sorted.some(f=>f.kind==='catalog-consumer'&&f.key===key)).map(([key])=>({key,classification:'Retain',rationale:'No literal consumer found in these source roots. Dynamic or protected legacy usage is not proven absent; this is not authorization to remove a catalog key.'})),totals:{occurrences:sorted.length,byKind:counts('kind'),bySurface:counts('surface'),byClassification:counts('classification')},usages:sorted};
const check=process.argv.includes('--check'),at=process.argv.indexOf('--output'),target=at>=0?process.argv[at+1]:'artifacts/v082/information-census.json';
if(check){const snapshot=JSON.parse(fs.readFileSync('docs/roadmap/v0.8.2-information-audit-current.json','utf8'));if(JSON.stringify(snapshot)!==JSON.stringify(report))throw Error('Current source census differs from the reviewed checkpoint snapshot. Regenerate and inspect the changed uses.');}
else{fs.mkdirSync(path.dirname(target),{recursive:true});fs.writeFileSync(target,JSON.stringify(report,null,2)+'\n');}
console.log(JSON.stringify({scannedFiles:report.scannedFiles,informationalKeyCandidates:keys.length,...report.totals}));
