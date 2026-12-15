// Example 5: Task 4 (Liber -> Evidence -> Lifeboat & Private/Revoked Denial).
const toc = await orraenix.liberRead({});
const ch1 = await orraenix.liberRead({ chapter_id: 'liber-computationis-ch01', max_bytes: 4096 });
const inbox = await orraenix.liberInbox({ limit: 10 });
const validEv = await orraenix.recordInspect({
  domain: 'library',
  reference: { key: { domain_id: 'library', local_id: 'alignment-artifact' }, revision_id: 'artifact-1' }
});
let deniedPrivate = null;
try {
  await orraenix.recordInspect({
    domain: 'library',
    reference: { key: { domain_id: 'library', local_id: 'private-fixture' }, revision_id: 'private-1' }
  });
} catch (e) {
  deniedPrivate = e.message;
}
return {
  edition: toc.data.edition,
  ch1_rev: ch1.data.reference.revision_id,
  ch1_text: ch1.data.text,
  inbox_count: inbox.data.items.length,
  valid_ev_id: validEv.key.local_id,
  deniedPrivate
};
