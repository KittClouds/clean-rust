"""Preserve admitted v04 requests; separately compile source-aware documents."""
from compatibility import compile_input as v04_compile
from source_state import document_pass,validate_document_support
from propositions import Boundary

def compile_input(envelope):
    try:
        if not isinstance(envelope,dict) or set(envelope)!={'schema','text'}:
            raise Boundary('UNSUPPORTED_INPUT','ENVELOPE_ABI')
        old=v04_compile(envelope)
        if old['interpretation_status']=='INTERPRETATION_VALID':return old
        frame,epistemics,proposal,document=document_pass(envelope)
        validate_document_support(envelope,frame,epistemics,proposal,document)
        return dict(interpretation_status='INTERPRETATION_VALID',execution_status='PENDING_TYPED_VALIDATION',typed_frame=frame,
            semantic_ir=proposal,epistemics=epistemics,issues=[],semantic_support=dict(status='VALIDATED',route='DOCUMENT_SOURCE_STATE_V05',
                shared_rules_disclosed=True,independent_entailment_model=False),discourse=proposal['discourse'],document=document)
    except Boundary as e:
        return dict(interpretation_status=e.status,execution_status='BLOCKED',typed_frame=None,issues=[e.reason],ambiguity_metadata=e.details)
    except (ValueError,TypeError,KeyError,StopIteration,IndexError) as e:
        return dict(interpretation_status='UNSUPPORTED_INPUT',execution_status='BLOCKED',typed_frame=None,issues=['SCHEMA_OR_SEMANTICS:'+str(e)])
