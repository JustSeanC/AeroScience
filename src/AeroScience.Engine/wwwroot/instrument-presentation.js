import {t} from './i18n.js';

// Presentation only: the API definition, readiness and retained provenance stay authoritative.
const sources=Object.freeze({
 'ambient-temperature':['temperature','simulator'],'ambient-pressure':['pressure','simulator'],'ambient-wind':['wind','simulator'],'ambient-density':['density','simulator'],
 'terrain-scanner':['terrain','terrain'],'thermal-imager':['thermal','thermal'],'multispectral-imager':['multispectral','multispectral'],'hyperspectral-imager':['hyperspectral','hyperspectral']
});
export function instrumentPresentation(definition){
 const kind=sources[definition?.id];
 return kind?{description:t('instrument.purpose.'+kind[0]),source:t('instrument.source.'+kind[1])}
  :{description:definition?.description||t('common.unavailable'),source:definition?.dataSource||t('common.unavailable')};
}
