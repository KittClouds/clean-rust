import json, re, os, hashlib

D = r'C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02'
EXP = r'C:\code land\clean-rust\experiments'
SEL = os.path.join(D, 'selection_v02')
MAN = os.path.join(SEL, 'G4V2_SELECTION_MANIFEST_V01.json')
COR = os.path.join(SEL, 'G4V2_CORPUS_V01.json')
OUT = os.path.join(SEL, 'G4V2_SELECTION_RECEIPT_V01.json')

m = json.load(open(MAN, encoding='utf-8'))
corpus_raw = open(COR, 'rb').read()
c = json.loads(corpus_raw.decode('utf-8'))
docs = c['docs']
ids = [d['doc_id'] for d in docs]

ver_key = re.compile(r'^\W{0,4}(?:\*\*|__)?\s*(version|doc version|document version|revision|rev|protocol version|release)\s*(?:\*\*|__)?\s*[:=|]', re.I)
date_key = re.compile(r'^\W{0,4}(?:\*\*|__)?\s*(date|created|last updated|updated|as of|effective|issued|frozen|sealed|written|timestamp|date\s*\(utc\))\s*(?:\*\*|__)?\s*[:=|]', re.I)
sref = re.compile(r'\b(version of|supersedes|supersede[sd]?|revision of|replaces|successor of|previous version|prior version|superseded by|revised from|rev of)\b', re.I)

fam_of = {}
for f in m['chosen_files']:
    if f['revision_family']:
        fam_of.setdefault(f['revision_family'], []).append(f['origin_path'])

per = []
for f in m['chosen_files']:
    op = f['origin_path']
    lines = open(os.path.join(EXP, op.replace('/', os.sep)), encoding='utf-8', errors='replace').read().splitlines()
    vk = set()
    dk = set()
    for l in lines:
        mv = ver_key.match(l.strip())
        if mv:
            vk.add(mv.group(1).lower())
        md = date_key.match(l.strip())
        if md:
            dk.add(md.group(1).lower())
    rec = {
        'origin_path': op,
        'revision_family': f['revision_family'],
        'labelled_version_field_present': bool(vk),
        'labelled_date_field_present': bool(dk),
        'labelled_field_key_types': sorted(['version:' + x for x in vk] + ['date:' + x for x in dk]),
        'authentic_version_or_date_stated': bool(vk or dk),
    }
    if f['revision_family']:
        name = os.path.basename(op)
        own = re.search(r'-(v\d\d)\.md$', name, re.I).group(1).lower()
        sibs = [re.search(r'-(v\d\d)\.md$', os.path.basename(o), re.I).group(1).lower()
                for o in fam_of[f['revision_family']] if o != op]
        text = '\n'.join(lines)
        sr_line_sib = False
        for l in lines:
            if sref.search(l) and any(re.search(r'\b' + s + r'\b', l, re.I) for s in sibs):
                sr_line_sib = True
        rec['family_member_self_identifies_as_same_work_mechanical'] = sr_line_sib
        rec['sibling_version_token_mentioned'] = any(re.search(r'\b' + s + r'\b', text, re.I) for s in sibs)
        rec['own_version_token_in_text'] = bool(re.search(r'\b' + own + r'\b', text, re.I))
    per.append(rec)

manifest_text = open(MAN, encoding='utf-8').read()
verify = {
    'corpus_doc_count': c['doc_count'],
    'corpus_docs_len': len(docs),
    'corpus_doc_ids_exact_G4V2_DOC_001_to_200': ids == ['G4V2-DOC-%03d' % i for i in range(1, 201)],
    'corpus_doc_ids_unique': len(set(ids)) == len(ids),
    'corpus_sha256_file': hashlib.sha256(corpus_raw).hexdigest(),
    'corpus_sha256_manifest': m['corpus_sha256'],
    'corpus_sha256_matches_manifest': hashlib.sha256(corpus_raw).hexdigest() == m['corpus_sha256'],
    'manifest_files_chosen': m['files_chosen'],
    'manifest_chosen_files_len': len(m['chosen_files']),
    'manifest_excerpts': m['excerpts'],
    'manifest_universe_files': m['universe_files'],
    'manifest_eligible_files': m['eligible_files'],
    'manifest_exclusion_reasons': m['exclusion_reasons'],
    'manifest_revision_families_seeded_count': len(m['revision_families_seeded']),
    'manifest_family_eligibility_count': m['family_eligibility_count'],
    'chosen_revision_family_member_counts': {k: len(v) for k, v in fam_of.items()},
    'corpus_text_sha256_duplicate_groups': len(docs) - len({d['text_sha256'] for d in docs}),
    'chosen_paragraph_hashes_total': sum(len(f['paragraph_sha256']) for f in m['chosen_files']),
    'chosen_paragraph_hashes_unique': len({p for f in m['chosen_files'] for p in f['paragraph_sha256']}),
    'chosen_origin_path_duplicates': len(m['chosen_files']) - len({f['origin_path'] for f in m['chosen_files']}),
    'manifest_contains_text_key': bool(re.search(r'"text"\s*:', manifest_text)),
    'corpus_docs_with_text_field': sum(1 for d in docs if 'text' in d),
    'corpus_doc_fields': sorted(docs[0].keys()),
}

receipt = {
    'schema': 'genesis.gate4_v02.selection_receipt/v1',
    'identity': {'model': 'Haiku 5.5', 'model_id': 'claude-haiku-5-5', 'role': 'independent AI selector'},
    'session_date_utc': '2026-11-30',
    'protocol': 'GATE4_V02_PROTOCOL_R22.md (section 4 selection, section 5 authenticity)',
    'stage0_hashes_checked': {
        'protocol_sha256_file': 'd246fa8ddaec14be918faf1e8093b3e1005f0d4321d11f332b291de170145bf4',
        'protocol_sha256_stage0': 'd246fa8ddaec14be918faf1e8093b3e1005f0d4321d11f332b291de170145bf4',
        'script_sha256_file': '4ab8604b60957a6c85f70845d605caf975ca426ccabc06e7e0c1eb95434b1b37',
        'script_sha256_stage0': '4ab8604b60957a6c85f70845d605caf975ca426ccabc06e7e0c1eb95434b1b37',
        'seed_commitment_sha256_stage0': 'ae19bad75806d794916759b25c91925c882269fe30cda38ef838a5b27a1084bf',
        'match': True,
    },
    'commands_run': [
        {'command': 'python -I SELECT_GATE4_V02_R22.py --seed <R2.2 seed> --check', 'exit_status': 0, 'output': 'commitment and script hash verified'},
        {'command': 'python -I SELECT_GATE4_V02_R22.py --seed <R2.2 seed>', 'exit_status': 0, 'output': 'selection completed; corpus_sha256 f8f5d5da90b132d69b64f353c40d795274888c9ba8709c6b39e7eb095340adfd; files_chosen 50; excerpts 200'},
        {'command': 'read-only structure, count and hash verification of selection_v02 outputs', 'exit_status': 0},
        {'command': 'read-only origin-path isolation check against gate4/, results/ and forbidden name tokens', 'exit_status': 0, 'output': '0 forbidden paths among 50'},
        {'command': 'first duplicate-check attempt in verification (inline code error: unhashable list key)', 'exit_status': 1, 'note': 'inline check only; no output file written; corrected re-run exit 0'},
        {'command': 'read-only label scan of 50 origin files (key labels and booleans only)', 'exit_status': 0},
        {'command': 'read-only family cross-reference boolean scan (6 members)', 'exit_status': 0},
        {'command': 'hash comparison against STAGE0_R22_FREEZE.json and file hashes', 'exit_status': 0},
        {'command': 'read-only Read and Grep of GATE4_V02_PROTOCOL_R22.md and SELECT_GATE4_V02_R22.py', 'exit_status': 0},
    ],
    'verification_results': verify,
    'per_file_metadata_review_section5': per,
    'summary_metadata': {
        'chosen_files_total': len(per),
        'with_labelled_version_field': sum(1 for r in per if r['labelled_version_field_present']),
        'with_labelled_date_field': sum(1 for r in per if r['labelled_date_field_present']),
        'with_authentic_version_or_date_stated': sum(1 for r in per if r['authentic_version_or_date_stated']),
        'family_members_total': sum(1 for r in per if r['revision_family']),
        'family_members_self_identifying_mechanical': sum(1 for r in per if r.get('family_member_self_identifies_as_same_work_mechanical')),
    },
    'deviations': 'Section 5 review was a deterministic label and token scan of each origin file, not a semantic judgement. A field counts only when a line is labelled version/revision or date/as-of/created/updated/frozen/sealed/written (key labels recorded, values not recorded). Title tokens such as v04 and unlabelled dates in body text were not counted as authentic statements. Family self-identification is mechanical: a line containing a version-relation phrase that names a sibling version token. Wording was not confirmed by a human or a semantic reading. No version, date or validity interval was inferred or added. One inline verification check raised a TypeError (exit 1) and was corrected and re-run; no output was affected. Origin files were read in-process only for this review; no document text appears in this receipt or the final report.',
}

with open(OUT, 'x', encoding='utf-8') as fh:
    json.dump(receipt, fh, indent=2, ensure_ascii=False)
print('written', OUT, os.path.getsize(OUT))
print('summary', receipt['summary_metadata'])
print('verify', verify['corpus_doc_ids_exact_G4V2_DOC_001_to_200'], verify['corpus_sha256_matches_manifest'], verify['manifest_contains_text_key'], verify['corpus_text_sha256_duplicate_groups'], verify['chosen_paragraph_hashes_unique'], verify['chosen_origin_path_duplicates'])
