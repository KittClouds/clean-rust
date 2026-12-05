"""Amended DAG scoring: AND membership/scope, source axes and epistemic states."""
from collections import Counter
from common import digest
from graph_v02 import validate, signatures, current_proposals
from score import counts


def contents(expression):
    if 'relation' in expression:
        return [expression]
    if expression['type'] == 'AND':
        return [leaf for member in expression['members'] for leaf in contents(member)]
    return contents(expression['target'])


def operator_tree(expression):
    if 'relation' in expression:
        return dict(content=expression)
    if expression['type'] == 'AND':
        return dict(type='AND', members=sorted((operator_tree(v) for v in expression['members']), key=digest))
    return {**{k: v for k, v in expression.items() if k != 'target'}, 'target': operator_tree(expression['target'])}


def constituents(graph):
    roots = dict(zip(graph['roots'], signatures(graph)))
    return [dict(span=c['span'], status=c['status'], reason=c['reason'],
                 meanings=sorted(digest(roots[r]) for r in c['root_ids'])) for c in graph['constituents']]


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
    expected_current = current_proposals(reference); predicted_current = [] if invalid else current_proposals(prediction)
    current = counts(expected_current, predicted_current)
    def neutral(proposal): return {k: v for k, v in proposal.items() if k != 'polarity'}
    # A wrong asserted predicate is an incorrect current assignment, but is not
    # necessarily promotion of that same noncurrent content. Keep both counts.
    noncurrent_contents = Counter(digest(c) for c in leaf_truth) - Counter(digest(neutral(c)) for c in expected_current)
    false_promotions = sum((Counter(digest(neutral(c)) for c in predicted_current) & noncurrent_contents).values())
    meaning_exact = invalid is None and joint['missed'] == 0 and joint['incorrect'] == 0
    strict = meaning_exact and evidence['missed'] == 0 and evidence['incorrect'] == 0 and constituent['missed'] == 0 and constituent['incorrect'] == 0
    strict = strict and reference['acquisition_status'] == prediction['acquisition_status']
    return dict(id=row['id'], joint=joint, content=counts(leaf_truth, leaf_proposed),
                operator_attachment=counts(map(operator_tree, truth), map(operator_tree, proposed)),
                evidence=evidence, constituents=constituent, current=current,
                false_operative_promotions=false_promotions, incorrect_current_assignments=current['incorrect'],
                meaning_exact=meaning_exact, graph_exact=strict, invalid_prediction=invalid,
                metric_unit='joint=root expressions including complete scoped conjunction; content=leaf occurrences',
                refusal_is_semantic_acquisition=False)


def aggregate(records):
    records = list(records); metrics = {}
    for key in ('joint', 'content', 'operator_attachment', 'evidence', 'constituents', 'current'):
        total = {k: sum(r[key][k] for r in records) for k in ('correct', 'expected', 'extracted', 'missed', 'incorrect')}
        n, m, correct = total['expected'], total['extracted'], total['correct']
        total.update(recall=correct/n if n else None, precision=correct/m if m else None, f1=2*correct/(n+m) if n+m else None)
        metrics[key] = total
    return dict(cases=len(records), metrics=metrics,
                meaning_exact_cases=sum(r['meaning_exact'] for r in records), graph_exact_cases=sum(r['graph_exact'] for r in records),
                false_operative_promotions=sum(r['false_operative_promotions'] for r in records),
                incorrect_current_assignments=sum(r['incorrect_current_assignments'] for r in records),
                invalid_cases=sum(r['invalid_prediction'] is not None for r in records), independent_examples_claim=False)
