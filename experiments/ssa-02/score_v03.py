"""Versioned current-time and false-promotion accounting corrections."""
from collections import Counter
from common import digest
from graph_v03 import current_proposals, validate, signatures
from score import counts
from score_v02 import contents, operator_tree, constituents, aggregate as previous_aggregate


def identity_links(graph, referents=None):
    by_id = {c['id']: c for c in graph['constituents']}; result = []
    for link in graph['unresolved_identity_links']:
        node_view = dict(graph, roots=[link['operator_id']])
        c = by_id[link['constituent_id']]
        result.append(dict(operator=signatures(node_view, referents=referents)[0],
            reference_field=link['reference_field'], span=link['span'],
            unresolved_constituent=dict(span=c['span'], status=c['status'], reason=c['reason'])))
    return result


def case(row, reference, prediction):
    validate(row, reference); invalid = None
    try: validate(row, prediction)
    except (ValueError, KeyError, TypeError) as error: invalid = repr(error)
    truth = signatures(reference); proposed = [] if invalid else signatures(prediction)
    joint = counts(truth, proposed)
    leaf_truth = [c for root in truth for c in contents(root)]
    leaf_proposed = [c for root in proposed for c in contents(root)]
    evidence = counts(signatures(reference, True), [] if invalid else signatures(prediction, True))
    constituent = counts(constituents(reference), [] if invalid else constituents(prediction))
    linkage = counts(identity_links(reference), [] if invalid else identity_links(prediction))
    expected_current = current_proposals(reference); predicted_current = [] if invalid else current_proposals(prediction)
    current = counts(expected_current, predicted_current)
    def neutral(value): return {k: v for k, v in value.items() if k != 'polarity'}
    noncurrent = Counter(digest(c) for c in leaf_truth) - Counter(digest(neutral(c)) for c in expected_current)
    remaining = Counter(digest(c) for c in expected_current); unmatched = []
    for proposed_fact in predicted_current:
        key = digest(proposed_fact)
        if remaining[key]: remaining[key] -= 1
        else: unmatched.append(proposed_fact)
    promotions = sum((Counter(digest(neutral(c)) for c in unmatched) & noncurrent).values())
    meaning_exact = invalid is None and not joint['missed'] and not joint['incorrect']
    strict = meaning_exact and not evidence['missed'] and not evidence['incorrect'] and not constituent['missed'] and not constituent['incorrect']
    strict = strict and reference['acquisition_status'] == prediction['acquisition_status']
    strict = strict and not linkage['missed'] and not linkage['incorrect']
    return dict(id=row['id'], joint=joint, content=counts(leaf_truth, leaf_proposed),
                operator_attachment=counts(map(operator_tree, truth), map(operator_tree, proposed)),
                evidence=evidence, constituents=constituent, identity_links=linkage, current=current,
                false_operative_promotions=promotions, incorrect_current_assignments=current['incorrect'],
                meaning_exact=meaning_exact, graph_exact=strict, invalid_prediction=invalid,
                metric_unit='joint=root expressions including full scoped conjunction; content=leaf occurrences',
                refusal_is_semantic_acquisition=False)


def aggregate(records):
    records = list(records); result = previous_aggregate(records)
    total = {k: sum(r['identity_links'][k] for r in records) for k in ('correct', 'expected', 'extracted', 'missed', 'incorrect')}
    n, m, correct = total['expected'], total['extracted'], total['correct']
    total.update(recall=correct/n if n else None, precision=correct/m if m else None, f1=2*correct/(n+m) if n+m else None)
    result['metrics']['identity_links'] = total
    return result
