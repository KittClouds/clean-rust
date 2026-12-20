import json,re,hashlib
from pathlib import Path
D=Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05')
heads=json.loads((D/'N05-HEADERS.json').read_text(encoding='utf-8-sig'))
controller=Path(r'C:\code land\northstar-singular-authority\mt5-authority\alpha-master-controller\mql5\Include\AlphaMasterStructure\MasterController.mqh')
ctrl_sha=hashlib.sha256(controller.read_bytes()).hexdigest()
prov_exact={'schema','dataset_schema','contract_version','contract_id','research_generation','run_key','invocation_id','snapshot','generation','symbol','timeframe','producer','producer_code','producer_instance','source_key','source_kind','local_id','family','family_code','role','build_id','controller_version','topology_version','auction_grammar_version','feature_schema_version','dataset_schema_version','producer_bundle_version','preset_id','canonical_instrument','data_source_id','data_fingerprint','source_fingerprint_hash','account_server','account_company','config_hash','config_text','terminal_hash','receipt_hash','contract_receipt_hash','structure_snapshot_hash','regional_basis_hash','evidence_id','node_id','related_node_id','attempt_id','episode_id','transit_id','event_id','event_sequence','attempt_event_sequence','direction','record_type','record_type_code','run_key_hash','contract','contract_id','source_key','invocation_id','data_source_id'}
time_exact={'market_time','timestamp','bar_time','closed_bar_time','calculation_bar_time','frozen_bar_time','regional_frozen_bar_time','frozen_at','window_start','window_end','start','end','start_bar','contact_bar','end_bar','duration_bars','duration_seconds','inside_seconds','update_us','oldest_source_time','newest_update_time','velocity_elapsed_bars'}
label_tokens=('accepted','break','reclaim','retest','resolution','completion','censor','outcome','terminal','attempts_started','attempts_resolved','attempts_censored','episodes_started','episodes_resolved','episodes_censored','transits_started','transits_resolved','transits_censored','events_emitted','active_attempts','active_episodes','active_transits','contract_violations','duplicate_primary_keys','orphan_foreign_keys','invalid_','missing_feature_rows','missing_context_attempts','row_balances','relational_valid','run_complete','contract_valid')
def classify(table,c):
    lo=c.lower()
    if lo in prov_exact or lo.endswith(('_id','_hash','_code','_version')) or lo.startswith(('producer_','data_source','source_fingerprint')):
        return 'IDENTIFIERS_AND_PROVENANCE','Stable identity, schema, provenance, enum code, or integrity field; never a pre-event feature.'
    if table in ('attempts','episodes','transits','events','structure_events'):
        if lo in time_exact or lo.endswith(('_time','_bar')): return 'CONTEXT_FRAME','Timestamp or frame coordinate attached to an already emitted lifecycle/event record; not a decision-time availability field.'
        return 'DELAYED_OUTCOME_OR_LABEL','Emitted lifecycle, event, movement, censoring, resolution, or outcome table; post-event by table semantics.'
    if table=='runs':
        if lo in ('start','end','window_start','window_end'): return 'CONTEXT_FRAME','Run/window temporal frame, not a feature.'
        return 'IDENTIFIERS_AND_PROVENANCE','Run manifest, configuration, contract validation, or aggregate receipt metadata.'
    if table=='context':
        if lo in time_exact: return 'CONTEXT_FRAME','Frozen/context frame timestamp; does not itself prove when the linked decision could consume it.'
        return 'IDENTIFIERS_AND_PROVENANCE','Context linkage/provenance metadata.'
    if table in ('inputs','nodes','features'):
        if lo in time_exact: return 'CONTEXT_FRAME','Frame/time coordinate; availability must be linked to market_time and close boundary.'
        return 'CAUSAL_PRE_EVENT_FEATURE','Candidate snapshot/input emitted at the oracle seam before Auction Observe in the local controller; not admitted until exact producer binding is restored and its invocation availability is joined.'
    return 'IDENTIFIERS_AND_PROVENANCE','Conservative default.'
columns={}; n_pre=0
for table,cols in sorted(heads.items()):
    arr=[]
    for c in cols:
        cat,basis=classify(table,c)
        if cat=='CAUSAL_PRE_EVENT_FEATURE': n_pre+=1
        arr.append({'column':c,'class':cat,'pre_event_admitted':False,'basis':basis})
    columns[table]=arr
obj={'contract':'NORTHSTAR_N05_CAUSAL_AVAILABILITY_CONTRACT_V1','disposition':'CLASSIFIED_WITH_SOURCE_PIN_LIMIT','schema_count':len(columns),'schemas':columns,'clock':{'interface_timestamp_storage':'Int64_unix_seconds','interface_timezone':'MT5_SERVER_not_coerced_to_UTC','market_time_local_source':'SymbolInfoTick(...).time; fallback TimeCurrent()','closed_bar_local_source':'iTime(symbol, master_timeframe, 1), which identifies the opening time of the last closed bar','m5_logical_bar_completion':'bar_time + 300 seconds in the MT5 server coordinate; do not convert to UTC without the missing offset/DST map','conservative_snapshot_availability_candidate':'max(market_time, frozen_bar_time + 300) when timeframe is M5; only applicable after confirming the linked invocation is the same producer run','explicit_available_time_column_present':False,'explicit_event_time_column_present':False,'timezone_dst':'Not normalized; broker/server offset and historical DST transitions are not carried in the schema, so cross-source UTC conversion is unverified.'},'source_evidence':{'pinned_osv1_commit':'9ced26cb3a7ae6aeefe6c1a2f63a493e28ceca48','pinned_release_contract':'research/market-objects/contracts/gate16_7_osv1_release.json states external MT5 source capsule absent and cold source regeneration NOT_EVALUABLE','pinned_integration_note':'research/auction-parity/mql5/INTEGRATION.md specifies Write after causal context and before Observe, disabled by default; it is an integration instruction, not evidence the sealed RG2 corpus was produced by that call','local_controller_path':str(controller),'local_controller_sha256':ctrl_sha,'local_controller_git_status':'untracked in current checkout; not present at the pinned 9ced commit as MasterController.mqh','local_controller_lines':'245-250 market_time from tick.time or TimeCurrent; 432 last-closed iTime shift 1; 440-447 oracle Write precedes Auction Observe','phase10_5_type_contract':'phase10_5/output/type_contract.json lines 3-6: on-disk null token \\N; Int64_unix_seconds; MT5_SERVER_not_coerced_to_UTC'},'admission':{'candidate_pre_event_fields_classified':n_pre,'pre_event_columns_admitted':0,'unverified_lookahead_columns_admitted':0,'reason':'The actual local pre-Observe seam is visible but its file is untracked and not bound to the pinned OSV1 release/corpus. A008 may use these fields only after an exact producer/source binding plus invocation availability join is supplied. Outcome/event tables are categorically excluded.'},'classification_note':'Exactly one of the four requested classes is assigned per column. Class is semantics; pre_event_admitted is a separate firewall decision.'}
(D/'CAUSAL-AVAILABILITY-CONTRACT.json').write_text(json.dumps(obj,sort_keys=True,indent=2)+'\n',encoding='utf-8')
print(json.dumps({'schemas':len(columns),'columns':sum(map(len,columns.values())),'candidate_pre_event':n_pre,'admitted':0,'sha256':hashlib.sha256((D/'CAUSAL-AVAILABILITY-CONTRACT.json').read_bytes()).hexdigest()}))
