"""Input-only sentence reordering for the frozen UB07 finite question grammar."""
import hashlib
import importlib.util
import re
from pathlib import Path


FF07_SOURCE = Path('C:/phoenix-target-overgraph/ff-ub-07-20261015-v01/source/compiler.py')
_spec = importlib.util.spec_from_file_location('ffub08_frozen_ub07_compiler', FF07_SOURCE)
_compiler = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_compiler)
compile_question = _compiler.compile_question


class UnsupportedObservation(ValueError):
    pass


def _segments(observation_text):
    if not isinstance(observation_text, str) or not observation_text:
        raise UnsupportedObservation('observation must be nonempty text')
    sentences = re.split(r'(?<=\.) ', observation_text)
    if not sentences or any(not sentence.endswith('.') for sentence in sentences):
        raise UnsupportedObservation('sentence boundaries are outside the frozen period-and-space format')
    if len(sentences) < 8:
        raise UnsupportedObservation('expected fixed two-sentence intro, fact block, and five-sentence completeness block')
    intro, facts, completeness = sentences[:2], sentences[2:-5], sentences[-5:]
    if not intro[0].startswith('These are the available reports.'):
        raise UnsupportedObservation('spotlight currently accepts only the original-English observation intro')
    if not completeness[0].startswith('Location and possession records are complete for these items:'):
        raise UnsupportedObservation('completeness block does not match the frozen original-English form')
    if not completeness[1].startswith('State records are complete for:') or not completeness[2].startswith('For a complete item record,'):
        raise UnsupportedObservation('completeness block shape changed')
    if not completeness[3].startswith('For a complete state record,') or not completeness[4].startswith('Other records are incomplete;'):
        raise UnsupportedObservation('completeness block shape changed')
    rebuilt = ' '.join([*intro, *facts, *completeness])
    if rebuilt != observation_text:
        raise UnsupportedObservation('segmentation did not reconstruct exact source bytes')
    return intro, facts, completeness


def _movement(order):
    new_position = {original_index: position for position, original_index in enumerate(order)}
    deltas = [abs(new_position[i] - i) for i in range(len(order))]
    return {
        'new_to_original_sentence_indexes': list(order),
        'original_to_new_sentence_indexes': [new_position[i] for i in range(len(order))],
        'actual_positions_changed': sum(delta != 0 for delta in deltas),
        'max_absolute_sentence_displacement': max(deltas, default=0),
        'mean_absolute_sentence_displacement': sum(deltas) / len(deltas) if deltas else 0.0,
    }


def _contains_any_name(sentence, names):
    tokens = set(re.findall(r'[A-Za-z][A-Za-z0-9]*', sentence))
    return bool(tokens.intersection(names))


def _control_order(text, canonical_question, unrelated_indexes, count):
    decorated = []
    for index in unrelated_indexes:
        payload = (text + '\x00' + canonical_question + '\x00' + str(index)).encode('utf-8')
        decorated.append((hashlib.sha256(payload).hexdigest(), index))
    chosen = {index for _, index in sorted(decorated)[:count]}
    return chosen


def build_interventions(observation_text, question_text):
    """Return input-only reference/spotlight/control observations and trace."""
    parsed = compile_question(question_text)
    if parsed['predicate_text_class'] != 'HOLDS':
        raise _compiler.UnsupportedQuestion('FF-UB-08 supports HOLDS questions only')
    intro, facts, completeness = _segments(observation_text)
    entity_names = {parsed['subject'], parsed['object_or_state']}
    relevant_indexes = [i for i, sentence in enumerate(facts) if _contains_any_name(sentence, entity_names)]
    relevant_set = set(relevant_indexes)
    unrelated_indexes = [i for i in range(len(facts)) if i not in relevant_set]
    n_relevant = len(relevant_indexes); n_unrelated = len(unrelated_indexes)
    eligible = n_relevant > 0 and n_unrelated >= n_relevant
    spotlight_order = [i for i in range(len(facts)) if i not in relevant_set] + relevant_indexes
    if eligible:
        chosen = _control_order(observation_text, parsed['canonical_question'], unrelated_indexes, n_relevant)
        assert len(chosen) == n_relevant and chosen.isdisjoint(relevant_indexes)
        control_order = [i for i in range(len(facts)) if i not in chosen] + [i for i in range(len(facts)) if i in chosen]
    else:
        chosen = set()
        control_order = list(range(len(facts)))
    ref_text = ' '.join([*intro, *facts, *completeness])
    spot_text = ' '.join([*intro, *(facts[i] for i in spotlight_order), *completeness])
    control_text = ' '.join([*intro, *(facts[i] for i in control_order), *completeness])
    assert ref_text == observation_text
    assert sorted(facts) == sorted(facts[i] for i in spotlight_order) == sorted(facts[i] for i in control_order)
    prefix = ' '.join(intro) + ' '
    suffix = ' ' + ' '.join(completeness)
    assert spot_text.startswith(prefix) and control_text.startswith(prefix)
    assert spot_text.endswith(suffix) and control_text.endswith(suffix)
    return {
        'status': 'BUILT', 'parsed_question': parsed,
        'observation_reference': ref_text, 'observation_spotlight': spot_text,
        'observation_control': control_text,
        'intro_sentences': intro, 'fact_sentences': facts, 'completeness_sentences': completeness,
        'relevant_fact_indexes': relevant_indexes, 'unrelated_fact_indexes': unrelated_indexes,
        'control_selected_unrelated_indexes': sorted(chosen),
        'relevant_sentence_count': n_relevant, 'unrelated_sentence_count': n_unrelated,
        'spotlight_selected_sentence_count': n_relevant,
        'control_selected_sentence_count': len(chosen),
        'spotlight_movement': _movement(spotlight_order),
        'control_movement': _movement(control_order),
        'spotlight_relevant_sentences_at_fact_block_tail': True,
        'control_count_matched_eligible': eligible,
        'spotlight_noop': spot_text == ref_text,
        'control_noop': control_text == ref_text,
        'unsupported_or_unmatched_control': None if eligible else ('NO_RELEVANT_FACTS' if n_relevant == 0 else 'INSUFFICIENT_UNRELATED_FACTS'),
        'fact_sentence_multiset_preserved': True,
        'intro_and_completeness_preserved_exactly': True,
        'selection_inputs': ['observation_text', 'question_text'],
        'uses_label_or_identity_metadata': False,
    }
