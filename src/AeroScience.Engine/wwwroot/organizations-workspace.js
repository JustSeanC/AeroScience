import {message} from './i18n.js';
import {node} from './workstation-ui.js';
import {researchOrganizations} from './research-organizations.js';
import {openSubmissionBuilder} from './submission-builder.js';

// One routed lifetime over the original organization controllers and authorities.
// Independent submission dialogs retain their own review/unsaved lifecycle.
export function organizationsWorkspace(root,api){
 let disposed=false;const lifetime=new AbortController();
 const active=()=>!disposed&&root.isConnected&&!root.hidden;
 const scopedApi=(path,body,options={})=>{
  if(!active())return Promise.reject(new DOMException('Workspace closed','AbortError'));
  if(body!==undefined)return api(path,body,options); // Never cancel an authorized mutation after sending it.
  const request=new AbortController(),abort=()=>request.abort();
  const signals=[lifetime.signal,options.signal].filter(Boolean);
  for(const signal of signals){if(signal.aborted)abort();else signal.addEventListener('abort',abort,{once:true});}
  return api(path,undefined,{...options,signal:request.signal}).finally(()=>{for(const signal of signals)signal.removeEventListener('abort',abort);});
 };
 root.replaceChildren(node('h1',message('nav.organizations')));
 const view=researchOrganizations(root,scopedApi,active,{dialogApi:api});
 const params=new URLSearchParams(location.hash.split('?')[1]||''),draft=params.get('submissionDraft');
 if(draft&&!params.has('connectOrganization')){
  params.delete('submissionDraft');history.replaceState(null,'',location.pathname+location.search+'#organizations'+(params.size?'?'+params:''));
  queueMicrotask(()=>{if(active())openSubmissionBuilder(api,{draftId:draft});});
 }
 return {hash:location.hash,dispose(){if(disposed)return;disposed=true;view.dispose();lifetime.abort();}};
}
