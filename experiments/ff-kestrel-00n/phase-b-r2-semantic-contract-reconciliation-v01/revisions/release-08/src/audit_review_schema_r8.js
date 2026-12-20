const fs = require('fs');
const path = require('path');
const Ajv2020 = require('ajv/dist/2020').default;

const root = path.resolve(__dirname, '..');
const annotationFile = path.join(root, 'validation', 'blind-key-local', 'R2_FRESH_BLIND_ANNOTATIONS_R8.jsonl');
const schema = JSON.parse(fs.readFileSync(path.join(root, 'SEMANTIC_OUTPUT_SCHEMA_v04.json'), 'utf8'));
const ajv = new Ajv2020({ allErrors: true, strict: true });
const validate = ajv.compile(schema);
const lines = fs.readFileSync(annotationFile, 'utf8').trimEnd().split(/\r?\n/);
for (let i = 0; i < lines.length; i++) {
  const row = JSON.parse(lines[i]);
  if (!validate(row)) {
    const e = validate.errors.map(x => `${x.instancePath} ${x.message}`).join('; ');
    throw new Error(`blind:${i + 1} ${row.document_id}: ${e}`);
  }
}
const receipt = {
  schema: 'ff-kestrel-00n.r8-blind-schema-audit.v1',
  validator: `Ajv ${require('ajv/package.json').version}`,
  documents_checked: lines.length,
  result: 'pass',
  target_comparison_performed: false,
  model_forward_executed: false,
  qual_generated: false,
};
const out = path.join(root, 'validation', 'adjudication-local', 'R8_BLIND_SCHEMA_VALIDATION.json');
fs.mkdirSync(path.dirname(out), { recursive: true });
fs.writeFileSync(out, JSON.stringify(receipt, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(receipt));
