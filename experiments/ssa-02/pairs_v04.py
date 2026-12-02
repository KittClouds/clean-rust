"""Deterministic paired intervention scoring, plus family-level denominators."""
from collections import Counter, defaultdict
from common import digest
from graph_v04 import signatures, validate
from score_v04 import case, aggregate, identity_links


def pair(rows, references, predictions, referents):
    if len(rows) != 2 or len(references) != 2 or len(predictions) != 2: raise ValueError('PAIR_CARDINALITY')
    entities = [{e['id']: e['type'] for e in row['entities']} for row in rows]
    if set(referents) != set(entities[1]) or set(referents.values()) != set(entities[0]) or len(set(referents.values())) != len(referents):
        raise ValueError('PAIR_REFERENT_BIJECTION')
    if any(entities[1][b] != entities[0][a] for b, a in referents.items()): raise ValueError('PAIR_REFERENT_TYPE')
    scored = [case(row, ref, pred) for row, ref, pred in zip(rows, references, predictions)]
    valid = all(r['invalid_prediction'] is None for r in scored)
    def canonical(graph, index, evidence=False):
        return Counter(digest(dict(reference_time=graph['reference_time'], expression=x)) for x in
                       signatures(graph, evidence, referents if index else None))
    def envelope(graph, index):
        roots = dict(zip(graph['roots'], signatures(graph, referents=referents if index else None)))
        result = [digest(dict(span=c['span'], status=c['status'], reason=c['reason'],
                       roots=sorted(digest(roots[r]) for r in c['root_ids']))) for c in graph['constituents']]
        result.append(digest(graph['acquisition_status']))
        result.extend(digest(v) for v in identity_links(graph, referents if index else None))
        return Counter(result)
    def delta(a, b): return dict(removed=dict(sorted((a-b).items())), added=dict(sorted((b-a).items())))
    expected = delta(canonical(references[0], 0), canonical(references[1], 1))
    observed = delta(canonical(predictions[0], 0), canonical(predictions[1], 1)) if valid else None
    expected_evidence = delta(canonical(references[0], 0, True), canonical(references[1], 1, True))
    observed_evidence = delta(canonical(predictions[0], 0, True), canonical(predictions[1], 1, True)) if valid else None
    expected_constituents = delta(envelope(references[0], 0), envelope(references[1], 1))
    observed_constituents = delta(envelope(predictions[0], 0), envelope(predictions[1], 1)) if valid else None
    both = all(s['graph_exact'] for s in scored)
    return dict(ids=[r['id'] for r in rows], both_graphs_exact=both,
                expected_delta=expected, observed_delta=observed, semantic_delta_exact=expected == observed,
                evidence_delta_exact=expected_evidence == observed_evidence,
                constituent_delta_exact=expected_constituents == observed_constituents,
                pair_exact=both and expected == observed and expected_evidence == observed_evidence and expected_constituents == observed_constituents,
                same_wrong_answer_not_success=True)


def families(rows, scored):
    if len(rows) != len(scored) or any(row['id'] != result['id'] for row, result in zip(rows, scored)): raise ValueError('FAMILY_ALIGNMENT')
    grouped = defaultdict(list)
    for row, result in zip(rows, scored): grouped[row['family']].append(result)
    return dict(families=len(grouped), all_member_graph_exact_families=sum(all(r['graph_exact'] for r in group) for group in grouped.values()),
                by_family={key: aggregate(group) for key, group in sorted(grouped.items())}, resampling_unit='family')
