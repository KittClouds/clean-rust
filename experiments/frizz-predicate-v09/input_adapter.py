"""SOURCE_SELECTED is provenance, never a supplied semantic target."""
def source_carrier(row):
    span=row['source_span']
    if isinstance(span,list):
        if len(span)!=2 or any(type(x) is not int for x in span):raise ValueError('INPUT_SPAN_TRANSPORT')
        start,end=span
        if not 0<=start<end or end-start!=len(row['text']):raise ValueError('INPUT_CODEPOINT_EXTENT')
        return dict(row,source_span=dict(start=start,end=end,quote=row['text']))
    return row

def parser_input(row):
    if row['source_status']!='SOURCE_SELECTED':return row
    return dict(row,source_status='NEUTRAL_UNSPECIFIED')

def provenance(row,result):
    if row['source_status']=='SOURCE_SELECTED':
        result['entry_context']=dict(source_status='SOURCE_SELECTED',semantic_scope_supplied=False,
            parser_default='NEUTRAL_UNSPECIFIED; wrappers and uncertainty must be acquired from text',
            source_selection_supplied=True)
    return result
