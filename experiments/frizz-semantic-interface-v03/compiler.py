"""Public compiler facade: interpretation, semantic support, typed ABI construction."""
from interpreter import interpret
from support import validate_support
from propositions import Boundary

def compile_input(envelope):
    try:
        if set(envelope)!={'schema','text'}:raise Boundary('UNSUPPORTED_INPUT','ENVELOPE_ABI')
        proposal=interpret(envelope);frame,epistemics=validate_support(envelope,proposal)
        return dict(interpretation_status='INTERPRETATION_VALID',execution_status='PENDING_TYPED_VALIDATION',typed_frame=frame,
            semantic_ir=proposal,epistemics=epistemics,issues=[],semantic_support=dict(status='VALIDATED',
                route=proposal['route'],shared_rules_disclosed=True,independent_entailment_model=False))
    except Boundary as e:
        return dict(interpretation_status=e.status,execution_status='BLOCKED',typed_frame=None,
                    issues=[e.reason],ambiguity_metadata=e.details)
    except (ValueError,TypeError,KeyError,StopIteration,IndexError) as e:
        return dict(interpretation_status='UNSUPPORTED_INPUT',execution_status='BLOCKED',typed_frame=None,issues=['SCHEMA_OR_SEMANTICS:'+str(e)])
