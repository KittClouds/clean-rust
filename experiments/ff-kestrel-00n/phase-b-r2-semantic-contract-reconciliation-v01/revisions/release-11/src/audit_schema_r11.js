const fs = require('fs');
const path = require('path');
const Ajv2020 = require('ajv/dist/2020').default;

const root = path.resolve(__dirname, '..');
const schema = JSON.parse(fs.readFileSync(path.join(root, 'SEMANTIC_OUTPUT_SCHEMA_v05.json'), 'utf8'));
const ajv = new Ajv2020({ allErrors: true, strict: true });
const validate = ajv.compile(schema);
let total = 0;
for (const split of ['train', 'dev']) {
  const file = path.join(root, 'data', split, 'gold_annotations.jsonl');
  const lines = fs.readFileSync(file, 'utf8').trimEnd().split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const row = JSON.parse(lines[i]);
    if (!validate(row)) {
      const e = validate.errors.map(x => `${x.instancePath} ${x.message}`).join('; ');
      throw new Error(`${split}:${i + 1} ${row.document_id}: ${e}`);
    }
    total++;
  }
}
const receipt = {
  schema: 'ff-kestrel-00n.schema-audit.v1',
  release: 'FF-KESTREL-00N-PB-R2-TEACHING-20261129-11',
  schema_dialect: schema.$schema,
  validator: `Ajv ${require('ajv/package.json').version}`,
  records_checked: total,
  result: 'pass',
  model_forward_executed: false,
};
const out = path.join(root, 'receipts', 'SCHEMA_VALIDATION_R11.json');
fs.mkdirSync(path.dirname(out), { recursive: true });
fs.writeFileSync(out, JSON.stringify(receipt, null, 2) + '\n', 'utf8');
console.log(JSON.stringify({ ...receipt, receipt: out }));


