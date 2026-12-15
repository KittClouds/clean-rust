// Example 4: Task 3 (Foxglove -> Hall generation change detection).
const p1 = await orraenix.recordCurrent({ domain: 'foxglove', local_id: 'chapter-one' });
let skewErr = null;
try {
  await orraenix.recordCurrent({ domain: 'foxglove', local_id: 'chapter-nine' });
} catch (e) {
  skewErr = e.message;
}
return { chapterOneRev: p1.current_revision_id, skewErr };
