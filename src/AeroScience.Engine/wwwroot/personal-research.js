import {message as localizedCopy,setPresentationText} from './i18n.js';
import {t as textForUI} from './i18n.js';
import {personalTemplateTools} from './research-templates.js';
import {openSubmissionBuilder,submissionHistory} from './submission-builder.js';
import {organizationAssignmentSummary,organizationClaimReview} from './organization-assignment-ui.js';
import {researchOrganizations} from './research-organizations.js';
import {procedureExample,showProcedureResult} from './flight-test-procedure.js';
import {customFlightRule,showCustomFlightEvidence} from './custom-flight-test.js';
import {sensorSummary,showSensorResult} from './experimental-sensor.js';
import {observationSummary,showObservationResult} from './observation-research.js';
import {surveySummary,showSurveyResult} from './survey-research.js';
import {atmosphericSummary,showAtmosphericResult} from './atmospheric-research.js';
import {newIdentity,node,informationDetails,disclosure,link} from './workstation-ui.js';
import {researchExperimentReview} from './personal-research-review.js';
import {flightRegimeFields,atmosphericFields,researchFields,researchDefinition,isAtmosphericResearch,isScienceResearch,researchCardTargets,researchStarterChoices,researchEntryActions} from './personal-research-start.js';
let epoch = 0, cardOffset = 0, resultOffset = 0;
let draft = null;
export function disposePersonalResearch() { epoch++; }

export async function personalResearch(root, api) {
  const run = ++epoch;
  const active = () => run === epoch && !root.hidden;
  root.replaceChildren(node('h1', localizedCopy("nav.myResearch")));
  const status = node('p', localizedCopy("ui.personalResearch.messageLoadingPersonalTestCards")); status.setAttribute('role', 'status'); root.append(status);
  const collaboration=node('section');root.append(collaboration);researchOrganizations(collaboration,api,active);const params=new URLSearchParams(location.hash.split('?')[1]||'');if(params.get('section')!=='organizations')submissionHistory(collaboration,api,active);const submission=params.get('submissionDraft');if(submission&&!params.has('connectOrganization')){params.delete('submissionDraft');window.history.replaceState(null,'',location.pathname+location.search+'#my-research'+(params.size?'?'+params:''));queueMicrotask(()=>{if(active())openSubmissionBuilder(api,{draftId:submission});});}
  const action = (label, handler, style = 'secondary') => {
    const b = node('button', label, style); b.type = 'button';
    b.onclick = async () => {
      if (b.disabled) return; b.disabled = true;
      try { await handler(); } catch (error) { if (active()) setPresentationText(status,error.message); }
      finally { if (b.isConnected) b.disabled = false; }
    };
    return b;
  };
  const field = (parent, label, value, type = 'number') => {
    const wrap = node('label', label), input = node('input'); input.type = type; input.value = value ?? '';
    if (type === 'number') { input.step = 'any'; input.required = true; }
    wrap.append(input); parent.append(wrap); return input;
  };
  try {
    const [cards, attempts, starters] = await Promise.all([api(`/api/research/cards?offset=${cardOffset}`), api(`/api/research/attempts?offset=${resultOffset}`),api('/api/research/starters')]);
    if (!active()) return;
    setPresentationText(status,'');
    const navigation=node('nav',undefined,'workspace-subnav');setPresentationText(navigation,localizedCopy('nav.sections',{name:textForUI('nav.myResearch')}),'aria-label');
    link(navigation,localizedCopy('research.explore'),'#missions','button primary');
    for(const [section,key] of [['saved','research.saved'],['templates','ui.researchTemplates.messageMyTemplates'],['authoring','research.authoring'],['results','research.savedResults']]){
      const query=new URLSearchParams(params);query.set('section',section);link(navigation,localizedCopy(key),'#my-research?'+query);
    }
    root.insertBefore(navigation,status);
    const starterOptions=node('details',undefined,'panel research-panel');starterOptions.id='personal-starters-panel';starterOptions.append(node('summary',localizedCopy('research.starterOptions')));starterOptions.open=params.get('section')==='starters';researchStarterChoices(starterOptions,api,starters,active);

    const editor = node('section', undefined, 'panel research-panel'),editorDetails=informationDetails(root,localizedCopy("ui.personalResearch.messageCreateOrEditAPersonalTestCard"));editorDetails.id='personal-card-editor';
    const renderEditor = () => {
      if(draft)editorDetails.open=true;
      const custom=!!draft?.procedure||draft?.templateId==='custom-flight-test'||!!draft?.flightRegime?.testPoint;const atmospheric=draft?.experimentalSensor||draft?.observationFlight||draft?.survey||draft?.atmosphericProfile||draft?.atmosphericTransect;editor.replaceChildren(node('h2',custom?localizedCopy("ui.personalResearch.messageCreateOrEditCustomTestCard"):draft?.experimentalSensor?localizedCopy("ui.personalResearch.messageEditExperimentalSensorCheckout"):draft?.observationFlight?localizedCopy("ui.personalResearch.messageEditScientificObservationFlight"):draft?.survey?localizedCopy("ui.personalResearch.messageEditTerrainTemperatureSurvey"):draft?.atmosphericTransect?localizedCopy("ui.personalResearch.messageEditAtmosphericTransect"):atmospheric?localizedCopy("ui.personalResearch.messageEditVerticalAtmosphericProfile"):draft?.id?localizedCopy("ui.personalResearch.messageEditFlightRegimeValidation"):localizedCopy("ui.personalResearch.messageCreateFlightRegimeValidation")));
      editor.append(node('p', atmospheric?localizedCopy("ui.personalResearch.messageChooseAchievableSamplingGoalsCollectionCoverageIs"):localizedCopy("ui.personalResearch.messageChooseTargetsAppropriateForYourAircraftResults")));
      const form = node('form'); form.id = 'research-card-form';
      const fields = node('div', undefined, 'research-grid');
      const name = field(fields, localizedCopy("ui.personalResearch.messageTestCardName"), draft?.name || 'Flight-Regime Validation', 'text'); name.required = true; name.maxLength = 100;
      const rule=draft?.flightRegime||starters.find(s=>s.id==='flight-regime').example;
      const targets=researchFields(fields,draft||{flightRegime:rule},{api,revision:draft?.revision||0});
      const read = () => ({...draft,id:draft?.id, revision:draft?.revision, name:name.value,
        procedure:draft?.procedure?targets.read():null,flightRegime:atmospheric||draft?.procedure?null:targets.read(),atmosphericProfile:draft?.atmosphericProfile?targets.read():null,atmosphericTransect:draft?.atmosphericTransect?targets.read():null,survey:draft?.survey?targets.read():null,observationFlight:draft?.observationFlight?targets.read():null,experimentalSensor:draft?.experimentalSensor?targets.read():null});
      form.oninput = () => { draft = read(); };
      const save = node('button', draft?.id ? localizedCopy("ui.personalResearch.messageSaveNewRevision") : localizedCopy("ui.personalResearch.messageSaveTestCard"), 'primary'); save.type = 'submit';if(targets.isSupported?.()===false)save.disabled=true;
      form.onsubmit = async event => {
        event.preventDefault(); if (save.disabled) return; save.disabled = true;
        const value = read();
        const editing=Array.from(fields.querySelectorAll('input,textarea,select,button'),control=>[control,control.disabled]);for(const [control]of editing)control.disabled=true;
        try {
          await api('/api/research/cards', {name:value.name, procedure:value.procedure, flightRegime:value.flightRegime,atmosphericProfile:value.atmosphericProfile,atmosphericTransect:value.atmosphericTransect,survey:value.survey,observationFlight:value.observationFlight,experimentalSensor:value.experimentalSensor, id:value.id || null, expectedRevision:value.revision || null});
          if (JSON.stringify(draft) === JSON.stringify(value)) draft = null;
          if (active()) { draft = null; await personalResearch(root, api); }
        } catch (error) { if (active()) setPresentationText(status,error.message); }
        finally { if (save.isConnected) { save.disabled = false; for(const [control,disabled]of editing)control.disabled=disabled; } }
      };
      form.append(fields, save, node('p', localizedCopy("ui.personalResearch.messageSavingARevisionKeepsEarlierCardsMission")));
      editor.append(form);
    };
    const author=action(localizedCopy("ui.personalResearch.messageCreateCustomTestCard"),()=>{draft={name:'Flight Test: Stable Operating Conditions',flightRegime:customFlightRule()};renderEditor();editor.scrollIntoView({block:'start'});editor.querySelector('input').focus();},'primary');
    const multiAuthor=action(localizedCopy("ui.personalResearch.messageCreateMultiPointTestCard"),()=>{draft={name:'Flight Test: Operating Envelope Demonstration',procedure:procedureExample()};renderEditor();editor.scrollIntoView({block:'start'});editor.querySelector('input').focus();},'secondary');
    renderEditor(); editorDetails.append(editor);
    const experiment=node('div');
    const review = node('section', undefined, 'panel research-panel'); review.id = 'personal-research-review';
    let reviewEpoch = 0;
    const showReview = async (card, selectedFlight = null, offset = 0) => {
      const request = ++reviewEpoch;
      review.replaceChildren(node('h2', localizedCopy("ui.personalResearch.messageReview",{value1:(String(card.name))})), node('p', localizedCopy("ui.personalResearch.messageLoadingCompletedFlights")));
      const flights = await api(`/api/research/cards/${card.id}/flights?offset=${offset}`);
      if (selectedFlight && !flights.some(f => f.id === selectedFlight)) {
        const [detail, research] = await Promise.all([api(`/api/missions/${selectedFlight}`), api(`/api/missions/${selectedFlight}/research`)]);
        if (!(research.planSnapshot?.researchCards??[research.planSnapshot?.researchCard]).some(ref=>ref?.id===card.id)) throw Error(textForUI("ui.personalResearch.messageThisRecordedFlightBelongsToADifferent"));
        if (detail.mission.status === 'recording') throw Error(textForUI("ui.personalResearch.messageEndThisFlightBeforeEvaluatingItsRecorded"));
        flights.unshift(detail.mission); // Exact history link can reference a flight beyond the current page.
      }
      if (!active() || request !== reviewEpoch) return;
      review.replaceChildren(node('h2', localizedCopy("ui.personalResearch.messageReview",{value1:(String(card.name))})), node('p', localizedCopy("ui.personalResearch.messageEachFlightUsesTheCardRevisionFrozen")));
      if(card.organizationAssignment){const recorded=flights.find(f=>f.id===selectedFlight)||flights[0];review.append(organizationAssignmentSummary(card,recorded?{flightId:recorded.id,startUtc:recorded.startedUtc,endUtc:recorded.endedUtc}:{},api));organizationClaimReview(review,api,card);review.append(action(localizedCopy("ui.organizationAssignmentUi.messageSubmitEvidence"),()=>openSubmissionBuilder(api,{cardId:card.id,flightId:recorded?.id})));}
      if (!flights.length) review.append(node('p', localizedCopy("ui.personalResearch.messageNoCompletedFlightsOnThisPageOpen")));
      else {
        const label = node('label', localizedCopy("ui.personalResearch.messageRecordedFlight")), select = node('select'); setPresentationText(select,localizedCopy("ui.personalResearch.messageRecordedFlight"),"aria-label"); label.append(select);
        for (const flight of flights) { const option = node('option', `${flight.name} · ${new Date(flight.startedUtc).toLocaleString()} · ${flight.status}`); option.value = flight.id; select.append(option); }
        if (flights.some(f => f.id === selectedFlight)) select.value = selectedFlight;
        review.append(label);
        const interval = node('div', undefined, 'research-grid');
        const start = field(interval, localizedCopy("ui.personalResearch.messageEvidenceStartUTC"), '', 'datetime-local'); start.step = '0.001';
        const end = field(interval, localizedCopy("ui.personalResearch.messageEvidenceEndUTC"), '', 'datetime-local'); end.step = '0.001';
        // HTML time controls support milliseconds; round inward rather than asking for bytes outside the recording.
        const setInterval = () => { const flight = flights.find(f => f.id === select.value); start.value = new Date(Date.parse(flight.startedUtc)+1).toISOString().slice(0,-1); end.value = new Date(flight.endedUtc).toISOString().slice(0,-1); };
        select.onchange = setInterval; setInterval();
        const result = node('div'); result.setAttribute('role', 'status');
        let lastEvaluation;
        if(isScienceResearch(card)){const advanced=node('details');advanced.append(node('summary',localizedCopy("ui.personalResearch.messageOptionalShorterCollectionIntervalUTC")),interval);review.append(advanced);}else review.append(interval);
        review.append(node('p', isScienceResearch(card)?localizedCopy("ui.personalResearch.messageReviewActualRetainedObservationsForTheSelected"):localizedCopy("ui.personalResearch.messageTimesAboveAreUTCNotLocalOr")),
          action(card.procedure?localizedCopy("ui.personalResearch.messageEvaluateMultiPointFlight"):card.experimentalSensor?localizedCopy("ui.personalResearch.messageEvaluateSensorCheckout"):card.observationFlight?localizedCopy("ui.personalResearch.messageEvaluateScientificObservations"):card.survey?localizedCopy("ui.personalResearch.messageEvaluateTerrainTemperatureSurvey"):card.atmosphericTransect?localizedCopy("ui.personalResearch.messageEvaluateAtmosphericTransect"):card.atmosphericProfile?localizedCopy("ui.personalResearch.messageEvaluateAtmosphericProfile"):localizedCopy("ui.personalResearch.messageEvaluateRecordedAttempt"), async () => {
            if (!start.value || !end.value) throw Error(textForUI("ui.personalResearch.messageChooseBothUTCTimesForThisRecorded"));
            const input = {flightId:select.value, startUtc:new Date(start.value+'Z').toISOString(), endUtc:new Date(end.value+'Z').toISOString(),cardId:card.id};
            const key = JSON.stringify(input);
            if (lastEvaluation?.key !== key) lastEvaluation = {key, requestId:newIdentity()};
            const attempt = await api('/api/research/attempts', {requestId:lastEvaluation.requestId, ...input});
            if (active() && request === reviewEpoch) { if(card.procedure)await showProcedureResult(result,api,attempt,()=>active()&&request===reviewEpoch);else if(card.experimentalSensor)await showSensorResult(result,api,attempt,()=>active()&&request===reviewEpoch);else if(card.observationFlight)await showObservationResult(result,api,attempt,()=>active()&&request===reviewEpoch);else if(card.survey)await showSurveyResult(result,api,attempt,()=>active()&&request===reviewEpoch);else if(isAtmosphericResearch(card))await showAtmosphericResult(result,api,attempt,()=>active()&&request===reviewEpoch);else result.replaceChildren(attemptView(attempt,api,{submission:false})); }
          }, 'primary'), result);
        const timeline=node('div');review.append(timeline);
        const showTimeline=async()=>{timeline.replaceChildren();const {researchFlightTimeline}=await import('./personal-research-flight.js');if(active()&&request===reviewEpoch)await researchFlightTimeline(timeline,api,select.value);};
        select.addEventListener('change',()=>showTimeline().catch(error=>setPresentationText(status,error.message)));await showTimeline();
      }
      review.append(action(localizedCopy("ui.personalResearch.messageNewerFlights"), () => showReview(card, null, Math.max(0, offset-20))), action(localizedCopy("ui.personalResearch.messageOlderFlights"), () => showReview(card, null, offset+20)));
      review.scrollIntoView({block:'nearest'});
    };
    const templateActions=personalTemplateTools(root,api,{cards,starters,refresh:()=>personalResearch(root,api)});const templateArea=root.querySelector('#my-templates');
    const authoring=node('section',undefined,'panel research-panel');authoring.id='personal-authoring';authoring.append(node('h2',localizedCopy('research.authoring')),author,multiAuthor,editorDetails);
    const savedHeading=node('h2',localizedCopy('research.saved'));savedHeading.id='personal-saved-heading';root.append(savedHeading);
    if (!cards.length) root.append(node('p', localizedCopy("ui.personalResearch.messageNoTestCardsOnThisPageCreate")));
    for (const card of cards) {
      const row=node('article',undefined,'panel research-panel');row.dataset.researchCardId=card.id;
      row.append(node('h3',card.name),node('p',localizedCopy("ui.personalResearchReview.messageRevision",{value1:String(card.revision),value2:String(researchCardTargets(card))})));
      if(!card.organizationAssignment)researchEntryActions(row,api,{card,starter:starters.find(s=>s.id===card.templateId)},active);
      row.append(action(card.procedure?localizedCopy("ui.personalResearch.messageReviewMultiPointFlight"):card.experimentalSensor?localizedCopy("ui.personalResearch.messageReviewSensorCheckout"):card.observationFlight?localizedCopy("ui.personalResearch.messageReviewScientificObservations"):card.survey?localizedCopy("ui.personalResearch.messageReviewTerrainTemperatureSurvey"):card.atmosphericTransect?localizedCopy("ui.personalResearch.messageReviewAtmosphericTransect"):card.atmosphericProfile?localizedCopy("ui.personalResearch.messageReviewAtmosphericProfile"):localizedCopy("ui.personalResearch.messageReviewRecordedFlight"),()=>showReview(card)),action(localizedCopy("ui.personalResearch.messageOverviewCompare"),()=>researchExperimentReview(experiment,api,card,active)));
      const definition=disclosure(row,localizedCopy('research.definitionTools'));definition.dataset.definitionTools='';
      if(!card.organizationAssignment){
        definition.append(action(localizedCopy("ui.personalResearch.messageOpenInMissionPlanner"),async()=>{const plan=await api(`/api/research/cards/${card.id}/plan`,{id:card.id,revision:card.revision});if(active())location.hash=`#planner?researchPlan=${plan.id}`;}));
        definition.append(action(localizedCopy("ui.personalResearch.messageEditCard"),()=>{draft=structuredClone(card);renderEditor();editor.scrollIntoView({block:'start'});editor.querySelector('input').focus();}));
      }else{
        row.prepend(organizationAssignmentSummary(card,{},api));link(row,localizedCopy("ui.organizationAssignmentUi.messageOpenMissionPlanner"),'#planner');organizationClaimReview(row,api,card);
      }
      templateActions(definition,card);root.append(row);
    }
    root.append(action(localizedCopy("ui.personalResearch.messageNewerCards"), async () => {cardOffset = Math.max(0,cardOffset-20); await personalResearch(root,api);}), action(localizedCopy("ui.personalResearch.messageOlderCards"), async () => {cardOffset += 20; await personalResearch(root,api);}), experiment, review);
    const saved=node('details',undefined,'panel research-panel');saved.id='personal-saved-results';saved.open=params.get('section')==='results';saved.append(node('summary',localizedCopy("ui.personalResearch.messageSavedLocalResultsAllEvaluations")),node('p',localizedCopy("ui.personalResearch.messageEverySavedEvaluationIsRetainedHereOverview")));
    if (!attempts.length) saved.append(node('p', localizedCopy("ui.personalResearch.messageNoSavedResultsOnThisPageReview")));
    for (const attempt of attempts) saved.append(attemptView(attempt,api));
    saved.append(action(localizedCopy("ui.personalResearch.messageNewerResults"), async () => {resultOffset = Math.max(0,resultOffset-20); await personalResearch(root,api);}), action(localizedCopy("ui.personalResearch.messageOlderResults"), async () => {resultOffset += 20; await personalResearch(root,api);}));root.append(saved,templateArea,authoring,starterOptions,collaboration);
    const query=new URLSearchParams(location.hash.split('?')[1]||'');const requestedCard=query.get('card');
    const selectedFlight = query.get('flight');
    if (selectedFlight) {
      const research = await api(`/api/missions/${encodeURIComponent(selectedFlight)}/research`);
      const refs=research.planSnapshot?.researchCards??(research.planSnapshot?.researchCard?[research.planSnapshot.researchCard]:[]);const ref=requestedCard?refs.find(r=>r.id===requestedCard):refs[0];
      if (active() && ref) await showReview(await api(`/api/research/cards/${ref.id}?revision=${ref.revision}`), selectedFlight);
    }else if(requestedCard&&active())await showReview(await api(`/api/research/cards/${encodeURIComponent(requestedCard)}`));
  } catch (error) { if (active()) setPresentationText(status,localizedCopy("ui.personalResearch.messagePersonalResearchCouldNotLoad",{value1:(String(error.message))})); }
}

export function attemptView(attempt,api,options={}) {
  const share=panel=>{if(api&&options.submission!==false&&attempt.card.organizationAssignment){const b=node('button',localizedCopy("ui.organizationAssignmentUi.messageSubmitEvidence"),'secondary');b.type='button';b.onclick=()=>openSubmissionBuilder(api,{flightId:attempt.flightId,cardId:attempt.card.id,resultId:attempt.id});panel.append(b);}return panel;};
  if(attempt.card.procedure){const panel=node('section');if(api)showProcedureResult(panel,api,attempt);return share(panel);}
  if(attempt.experimentalSensor){const panel=sensorSummary(attempt);if(api){const control=node('button',localizedCopy("ui.personalResearch.messageOpenSensorCheckout"),'secondary');control.type='button';const detail=node('div');control.onclick=()=>showSensorResult(detail,api,attempt);panel.append(control,detail);}return share(panel);}
  if(attempt.observationFlight){const panel=observationSummary(attempt);if(api){const control=node('button',localizedCopy("ui.personalResearch.messageOpenScientificObservations"),'secondary');control.type='button';const detail=node('div');control.onclick=()=>showObservationResult(detail,api,attempt);panel.append(control,detail);}return share(panel);}
  if(attempt.survey){const panel=surveySummary(attempt);if(api){const control=node('button',localizedCopy("ui.personalResearch.messageOpenSurveyResults"),'secondary');control.type='button';const detail=node('div');control.onclick=()=>showSurveyResult(detail,api,attempt);panel.append(control,detail);}return share(panel);}
  if(attempt.atmosphericProfile){const panel=atmosphericSummary(attempt);if(api){const button=node('button',attempt.card.atmosphericTransect?localizedCopy("ui.personalResearch.messageOpenAtmosphericTransect"):localizedCopy("ui.personalResearch.messageOpenAtmosphericProfile"),'secondary');button.type='button';const detail=node('div');button.onclick=()=>showAtmosphericResult(detail,api,attempt);panel.append(button,detail);}return share(panel);}
  const panel = node('article', undefined, 'panel research-panel');
  const outcome = {pass:textForUI("ui.scienceAnalysis.messagePass"), fail:textForUI("ui.campaignProgressUi.messageFail"), insufficientEvidence:textForUI("ui.campaignProgressUi.messageInsufficientEvidence")}[attempt.outcome] || textForUI("localization.unknownValue");
  if(attempt.automatic)panel.append(node('p',localizedCopy("ui.personalResearch.messageAutomaticAttemptOriginalSequences",{value1:(String(attempt.automatic.policyVersion)),value2:(String(attempt.automatic.firstSequence)),value3:(String(attempt.automatic.lastSequence))})));
  panel.append(node('h3', `${attempt.card.name} — ${outcome}`), node('p', attempt.explanation),
    node('p', attempt.card.flightRegime.testPoint?localizedCopy("ui.personalResearch.messageCardRevision",{value1:(String(researchCardTargets(attempt.card))),value2:(String(attempt.card.revision))}):researchCardTargets(attempt.card)),
    node('p', localizedCopy("ui.personalResearch.messageLongestSupportedHoldSecondsRequiredSeconds",{value1:(String(attempt.longestSupportedHoldSeconds.toFixed(1))),value2:(String(attempt.card.flightRegime.holdSeconds)),value3:(String(attempt.card.revision))})),
    node('p', localizedCopy("ui.personalResearch.messageEvidenceToRecordedSamples",{value1:(String(attempt.startUtc)),value2:(String(attempt.endUtc)),value3:(String(attempt.evidence.sampleCount)),value4:(String(attempt.evidence.source === 'simulator' ? textForUI("ui.personalResearch.messageRecordedSimulatorTelemetry") : attempt.evidence.source === 'simulated' ? textForUI("ui.personalResearch.messageSyntheticDemoTelemetryNotAnInstalledMSFSTest") : textForUI("ui.personalResearch.messageSourceUnavailableNoTelemetrySourceTypeInferred")))})));
  const details = node('details'); details.append(node('summary', localizedCopy("ui.personalResearch.messageEvidenceReferences")), node('p', localizedCopy("ui.personalResearch.messageFlightOriginalTelemetrySequences",{value1:(String(attempt.flightId)),value2:(String(attempt.evidence.firstSequence)),value3:(String(attempt.evidence.lastSequence))})),
    node('p', localizedCopy("ui.personalResearch.messageEvaluatorEvidenceSHA256PlanSHA256",{value1:(String(attempt.evaluatorVersion)),value2:(String(attempt.evidence.sha256)),value3:(String(attempt.evidence.planSha256))})));
  panel.append(organizationAssignmentSummary(attempt.card,attempt,api),details);
  if(attempt.card.flightRegime.testPoint&&api){const button=node('button',localizedCopy("ui.personalResearch.messageInspectCustomTestEvidence"),'secondary');button.type='button';const detail=node('div');button.onclick=()=>showCustomFlightEvidence(detail,api,attempt);panel.append(button,detail);}
  return share(panel);
}
