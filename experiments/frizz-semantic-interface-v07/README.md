# FRIZZ-v07: learned-first document routing

Separate executable engineering iteration; v01–v06 are read-only. This is a
measured routing repair, not a claim of general natural-language understanding.

Fresh qualification failed: 0/172 valid meanings, 23/52 boundary statuses.
Delivered punctuation corruption and a frozen quote-scanner defect constrain
interpretation. Keep the exact typed path and previously supported v06 path
as working references; do not deploy v07 as a general language front end.

## Run

Use the installed CPU runtime, without Python bytecode writes:

```powershell
$py = 'D:/phoenix-upstream/gliner25-eval-20260825/py312/Scripts/python.exe'
$src = 'C:/code land/clean-rust/experiments/frizz-semantic-interface-v07'
& $py -B "$src/cli.py" nl input.json output.json
& $py -B "$src/cli.py" nl-batch envelopes.jsonl outputs.jsonl
& $py -B "$src/cli.py" typed-batch original-bank-inputs.jsonl typed-outputs.jsonl
& $py -B -m unittest discover -s $src -p 'test_*.py' -v
```

Outputs and their work directories must not exist. Generated receipts are
create-only. The workspace is the executable location; the package source
snapshot is provenance, not a relocatable installation.

## Input and output

Natural-language input is exactly `{schema,text}`, the existing public v02 ABI.
The schema declares world mechanics, entities/aliases, ordered candidate labels
and role bindings, primary agent and locations. No reference frames or hidden
state fields are accepted. Batch rows are envelopes, not audit case wrappers.

The output includes compiler interpretation/execution status, typed frame when
admitted, source routing/partial claims, validated engine result or explicit
world clarification, and conditional authority. Language clarification is not
domain ASK. The adapter never performs tool actions.

## Architecture

Structural character scan → every nonblank span receives frozen-NLI features →
small routing head → contextual source graph → sealed v06 proposition/binding
interpreter → unchanged typed validator and exact native engine.

Raw spans partition every source character, including punctuation and whitespace.
Quotations are retained across lines. Colon fragments receive proposals; a
confident BODY composite can reconnect a menu introduction and its body.
Learned headings establish scope. Unresolved material blocks the new path.
Established v06 successes are retained only after the entire raw document has
reached learned routing; their existing complete interpretation remains the
resolution evidence. This is not a new hard safety certificate.

## Reproduction and limits

`SELECTED-BUILD.json` pins source, both inherited and new heads, model/tokenizer,
runtime, native binaries, scorer and Chief metadata. The new head has one capped
800-update CPU fit over opened v06 source-role certificates, family-disjoint
fit/selection/audit groups. No backbone training, new extraction, larger model,
architecture search, proposition-threshold weakening or hidden truth input.

`diagnostic.py` has a reference-routing mode ONLY for opened diagnostic cases.
It receives authored body boundaries/source roles and source IDs, never gold
fact values or frames. It is NOT the public compiler or a deployable oracle.

See REPORT.md for the measured failure boundary, historical regression scope,
qualification outcome, performance and recommended next experiment. Do not
repair the opened independent audit or overwrite failed attempts.
