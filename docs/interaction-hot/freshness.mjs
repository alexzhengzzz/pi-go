// Local Interaction Hot gate. No network or shared subscription state.
export function eligible(item, evidence, edition, previouslyReported = new Set()) {
  const end = Date.parse(edition+'T08:00:00+08:00');
  if (!Number.isFinite(end) || new Date(end).toISOString().slice(0,10)!==edition) throw Error('Invalid edition');
  const fresh = value => typeof value==='string' && /T.*(?:Z|[+-]\d\d:\d\d)$/.test(value)
    && Date.parse(value)>=end-86400000 && Date.parse(value)<end;
  return Boolean(fresh(item.date) && fresh(evidence?.firstPublicAt)
    && evidence?.verifiedNewInteraction===true && evidence.eventKey
    && !previouslyReported.has(evidence.eventKey) && /^https?:\/\//.test(evidence.proofUrl));
}
