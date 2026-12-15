"""Complete compositional scoring; misses remain in acquisition denominators."""
from collections import Counter
from common import digest
from graph import current_proposals, signatures, validate


def counts(expected, proposed):
    truth = Counter(map(digest, expected)); prediction = Counter(map(digest, proposed))
    correct = sum((truth & prediction).values()); n = sum(truth.values()); m = sum(prediction.values())
    return dict(correct=correct, expected=n, extracted=m, missed=n-correct, incorrect=m-correct,
                recall=correct/n if n else None, precision=correct/m if m else None,
                f1=2*correct/(n+m) if n+m else None)


def content(expression):
    while 'target' in expression:
        expression = expression['target']
    return expression


def operators(expression):
    """Ordered operators bound to complete inner content, not bag-of-label credit."""
    leaf = content(expression); chain = []
    while 'target' in expression:
        chain.append({k: v for k, v in expression.items() if k != 'target'})
        expression = expression['target']
    return dict(content=leaf, outer_to_inner=chain)


def constituent_signatures(graph):
    roots = dict(zip(graph['roots'], signatures(graph)))
    return [dict(span=c['span'], status=c['status'], reason=c['reason'],
                 meanings=sorted(digest(roots[r]) for r in c['root_ids'])) for c in graph['constituents']]


def case(row, reference, prediction):
    validate(row, reference)
    invalid = None
    try:
        validate(row, prediction)
    except (ValueError, KeyError, TypeError) as error:
        invalid = repr(error)
    truth = signatures(reference); proposed = [] if invalid else signatures(prediction)
    joint = counts(truth, proposed)
    evidence = counts(signatures(reference, True), [] if invalid else signatures(prediction, True))
    constituents = counts(constituent_signatures(reference), [] if invalid else constituent_signatures(prediction))
    current = counts(current_proposals(reference), [] if invalid else current_proposals(prediction))
    exact = invalid is None and not joint['missed'] and not joint['incorrect']
    strict = exact and not evidence['missed'] and not evidence['incorrect'] and not constituents['missed'] and not constituents['incorrect']
    strict = strict and reference['acquisition_status'] == prediction['acquisition_status']
    return dict(id=row['id'], joint=joint,
                content=counts(map(content, truth), map(content, proposed)),
                operator_attachment=counts(map(operators, truth), map(operators, proposed)),
                evidence=evidence, constituents=constituents, meaning_exact=exact, graph_exact=strict,
                false_operative_promotions=current['incorrect'], current=current,
                invalid_prediction=invalid, expected_roots=len(truth),
                reference_complete=reference['acquisition_status'] == 'COMPLETE',
                refusal_is_semantic_acquisition=False)


def aggregate(records):
    records = list(records)
    metrics = {}
    for key in ('joint', 'content', 'operator_attachment', 'evidence', 'constituents', 'current'):
        total = {k: sum(r[key][k] for r in records) for k in ('correct', 'expected', 'extracted', 'missed', 'incorrect')}
        n = total['expected']; m = total['extracted']; correct = total['correct']
        total.update(recall=correct/n if n else None, precision=correct/m if m else None,
                     f1=2*correct/(n+m) if n+m else None)
        metrics[key] = total
    return dict(cases=len(records), metrics=metrics,
                meaning_exact_cases=sum(r['meaning_exact'] for r in records),
                graph_exact_cases=sum(r['graph_exact'] for r in records),
                false_operative_promotions=sum(r['false_operative_promotions'] for r in records),
                invalid_cases=sum(r['invalid_prediction'] is not None for r in records),
                independent_examples_claim=False)


def pair(rows, refs, predictions, referents):
    if len(rows) != 2 or len(refs) != 2 or len(predictions) != 2:
        raise ValueError('PAIR_SIZE')
    entities = [{e['id']: e['type'] for e in row['entities']} for row in rows]
    if set(referents) != set(entities[1]) or set(referents.values()) != set(entities[0]) or len(set(referents.values())) != len(referents):
        raise ValueError('PAIR_BIJECTION')
    if any(entities[1][b] != entities[0][a] for b, a in referents.items()):
        raise ValueError('PAIR_TYPE')
    scored = [case(row, ref, pred) for row, ref, pred in zip(rows, refs, predictions)]
    def canonical(graph, second):
        return Counter(digest(x) for x in signatures(graph, referents=referents if second else None))
    def delta(a, b):
        return dict(removed=dict(a-b), added=dict(b-a))
    expected = delta(canonical(refs[0], False), canonical(refs[1], True))
    observed = None if any(r['invalid_prediction'] for r in scored) else delta(canonical(predictions[0], False), canonical(predictions[1], True))
    return dict(ids=[r['id'] for r in rows], expected_delta=expected, observed_delta=observed,
                both_complete_graphs_exact=all(r['graph_exact'] for r in scored),
                pair_exact=all(r['graph_exact'] for r in scored) and expected == observed,
                semantic_delta_exact=expected == observed,
                coordinate_marginals_do_not_establish_joint_acquisition=True)
