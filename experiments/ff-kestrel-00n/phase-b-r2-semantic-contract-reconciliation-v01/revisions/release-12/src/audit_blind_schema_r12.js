const fs = require('fs');
const path = require('path');
const Ajv2020 = require('ajv/dist/2020').default;

const root = path.resolve(__dirname, '..');
const privateDir = path.join(root, 'validation', 'blind-key-local');
const schema = JSON.parse(fs.readFileSync(path.join(root, 'SEMANTIC_OUTPUT_SCHEMA_v05.json'), 'utf8'));
const rows = fs.readFileSync(path.join(privateDir, 'R2_FRESH_BLIND_ANNOTATIONS_R12.jsonl'), 'utf8')
  .trimEnd().split(/\r?\n/).map(line => JSON.parse(line));
const ajv = new Ajv2020({ allErrors: true, strict: true });
const validate = ajv.compile(schema);
const seen = new Set();
for (let i = 0; i < rows.length; i++) {
  const row = rows[i];
  if (seen.has(row.document_id)) throw new Error(`duplicate document_id: ${row.document_id}`);
  seen.add(row.document_id);
  if (!validate(row)) {
    const errors = validate.errors.map(x => `${x.instancePath} ${x.message}`).join('; ');
    throw new Error(`row ${i + 1} ${row.document_id}: ${errors}`);
  }
}
const receipt = {
  schema: 'ff-kestrel-00n.r12-blind-schema-audit.v1',
  validator: `Ajv ${require('ajv/package.json').version}`,
  schema_version: schema.$id,
  rows_checked: rows.length,
  unique_document_ids: seen.size,
  result: 'pass',
  source: 'private blind annotation packet; no gold or target read',
  target_comparison_performed: false,
  qual_generated: false,
  model_forward_executed: false,
};
const outDir = path.join(root, 'validation', 'adjudication-local');
fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, 'R12_BLIND_SCHEMA_AUDIT.json'), JSON.stringify(receipt, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(receipt));
