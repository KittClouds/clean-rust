"""Trusted symbolic successes first; learned compact proposals for new documents."""
from ancestor import compile_old,MODULES
from document_state import compile_document,Boundary
def compile_input(envelope,learned=True):
    old=compile_old(envelope)
    if old['interpretation_status']=='INTERPRETATION_VALID':return old
    try:
        if not isinstance(envelope,dict) or set(envelope)!={'schema','text'}:raise Boundary('UNSUPPORTED_INPUT','ENVELOPE_ABI')
        frame,epistemics,ir,doc=compile_document(envelope,learned)
        for n in doc['nodes']:
            for name in ('source_span','content_span'):
                s=n[name]
                if envelope['text'][s['start']:s['end']]!=s['quote']:raise Boundary('UNSUPPORTED_INPUT','SOURCE_SPAN_MISMATCH')
        return dict(interpretation_status='INTERPRETATION_VALID',execution_status='PENDING_TYPED_VALIDATION',typed_frame=frame,semantic_ir=ir,
            epistemics=epistemics,issues=[],document=doc,discourse=ir['discourse'],semantic_support=dict(status='MODEL_ASSESSED',
                route='FROZEN_NLI_COMPACT_V06',shared_role_proposition_representation=True,independent_entailment_model=False,
                deterministic_schema_validation_required=True,model_confidence_is_not_authority=True))
    except Boundary as e:
        return dict(interpretation_status=e.status,execution_status='BLOCKED',typed_frame=None,issues=[e.reason],ambiguity_metadata=e.details)
    except (ValueError,KeyError,TypeError,IndexError,StopIteration) as e:
        return dict(interpretation_status='UNSUPPORTED_INPUT',execution_status='BLOCKED',typed_frame=None,issues=['SCHEMA_OR_SEMANTICS:'+str(e)])
