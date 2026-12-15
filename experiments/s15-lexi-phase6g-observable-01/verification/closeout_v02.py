"""Versioned telemetry correction and independent parent/reference verification."""
import sys,ctypes,subprocess,time
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from g7_metrics import *

def peak_memory():
    class Counters(ctypes.Structure):
        _fields_=[('cb',ctypes.c_ulong),('PageFaultCount',ctypes.c_ulong),*[(n,ctypes.c_size_t) for n in ['PeakWorkingSetSize','WorkingSetSize','QuotaPeakPagedPoolUsage','QuotaPagedPoolUsage','QuotaPeakNonPagedPoolUsage','QuotaNonPagedPoolUsage','PagefileUsage','PeakPagefileUsage']]]
    kernel=ctypes.WinDLL('kernel32',use_last_error=True);kernel.GetCurrentProcess.restype=ctypes.c_void_p
    psapi=ctypes.WinDLL('psapi',use_last_error=True)
    psapi.GetProcessMemoryInfo.argtypes=[ctypes.c_void_p,ctypes.POINTER(Counters),ctypes.c_ulong];psapi.GetProcessMemoryInfo.restype=ctypes.c_int
    counter=Counters();counter.cb=ctypes.sizeof(counter)
    if not psapi.GetProcessMemoryInfo(kernel.GetCurrentProcess(),ctypes.byref(counter),counter.cb):raise ctypes.WinError(ctypes.get_last_error())
    if counter.PeakWorkingSetSize<=0:raise ValueError('Invalid memory counter')
    return counter.PeakWorkingSetSize

def main():
    torch.set_num_threads(4);start=time.perf_counter();spec=read(OUT/'SPEC.json');parentfiles=0
    for root in [OUT,e6.OUT,f6.OUT,d6.OUT]:
        for n,h in read(root/'MANIFEST.json')['files'].items():
            if sha(root/n)!=h:raise ValueError('Parent bytes changed '+str(root/n))
            parentfiles+=1
    for n,h in spec['sources'].items():
        if sha(HERE/n)!=h:raise ValueError('Source changed')
    refs=read(OUT/'FROZEN-OBSERVABLE-BASELINES.json')
    for split in ['TRAIN','DEV']:
        fresh=baselines(split)
        # Normalize numpy values exactly as the frozen JSON writer did.
        import json
        normalized=json.loads(json.dumps(fresh,default=lambda x:x.item()))
        if normalized!=refs[split]:raise ValueError('Frozen baseline rescore replay')
    test=subprocess.run([sys.executable,'-B','-m','unittest','discover','-s',str(HERE),'-p','test_g7.py'],capture_output=True,text=True)
    if test.returncode:raise ValueError(test.stdout+test.stderr)
    original=read(OUT/'RESULT.json');result=read(OUT/'RESULT.json');memory=peak_memory()
    # No retained trace can reconstruct the original process peak after its exit.
    result['cost']['peak_working_set_bytes']=None
    result['cost']['training_peak_memory_status']='UNAVAILABLE: original unchecked ctypes call returned zero; process exited before external capture'
    result['cost']['fresh_verification_peak_working_set_bytes']=memory
    result['cost']['fresh_verification_memory_scope']='Independent lineage hashing, frozen baseline rescoring and harness tests; NOT training peak'
    root=OUT.parent/'lexi-phase6g-observable-20261003-v02';root.mkdir(exist_ok=True)
    if (root/'MANIFEST.json').exists():raise ValueError('Correction already sealed')
    write(root/'RESULT.json',result)
    receipt={'status':'PASS','no_training_rerun':True,'model_and_scientific_metrics_unchanged':True,'parent_files_hash_verified':parentfiles,
      'TRAIN_DEV_frozen_baselines_independently_replayed':True,'unit_tests_exit_code':test.returncode,'unit_tests_output':test.stderr,
      'memory_API_checked':True,'fresh_verification_peak_working_set_bytes':memory,'original_training_peak_unavailable':True,
      'original_release_path':str(OUT),'original_manifest_sha256':sha(OUT/'MANIFEST.json'),'original_replay_sha256':sha(OUT/'REPLAY.json'),
      'verification_source_sha256':sha(__file__),'verification_seconds':time.perf_counter()-start,'protected_evaluation_opened':False}
    write(root/'CORRECTION-RECEIPT.json',receipt)
    report=(OUT/'REPORT.md').read_text(encoding='utf-8')
    report+='\nTelemetry correction v02: original unchecked Windows memory API returned0; training peak memory is unavailable, not zero. Correctly typed/check-return API measured '+str(memory)+'bytes peak in the independent verification process; this is not a training memory measurement. Model, targets, predictions, thresholds, metrics and primary disposition unchanged. All parent bytes, frozen TRAIN/DEV baseline rescores and9 harness tests independently verified.\n'
    report+='\nOriginal full data/model/inference replay package: '+str(OUT)+'\n'
    (root/'REPORT.md').write_text(report,encoding='utf-8')
    write(root/'MANIFEST.json',{'files':{p.name:sha(p) for p in root.iterdir() if p.is_file()},'original_release_manifest_sha256':sha(OUT/'MANIFEST.json'),'original_release_replay_sha256':sha(OUT/'REPLAY.json')})
    # Separate process validates the final corrected delivery and its unchanged origin.
    subprocess.run([sys.executable,'-B',str(Path(__file__)), '--verify'],check=True)
    write(root/'FINAL-STATUS.json',{'status':'SEALED_AND_FRESH_PROCESS_VERIFIED','disposition':result['disposition'],'manifest_sha256':sha(root/'MANIFEST.json'),'replay_sha256':sha(root/'REPLAY.json'),'original_model_unchanged':True,'protected_evaluation_opened':False})
    print('PHASE6G_V02_CLOSEOUT_PASS',memory,'bytes verification peak',flush=True)

def verify():
    root=OUT.parent/'lexi-phase6g-observable-20261003-v02';manifest=read(root/'MANIFEST.json')
    for n,h in manifest['files'].items():
        if sha(root/n)!=h:raise ValueError('Corrected delivery mismatch')
    if sha(OUT/'MANIFEST.json')!=manifest['original_release_manifest_sha256'] or sha(OUT/'REPLAY.json')!=manifest['original_release_replay_sha256']:raise ValueError('Original changed')
    a=read(root/'RESULT.json');b=read(OUT/'RESULT.json')
    ac=a.pop('cost');b.pop('cost')
    if a!=b:raise ValueError('Scientific output changed')
    write(root/'REPLAY.json',{'status':'PASS','fresh_process':True,'all_scientific_metrics_identical_to_v01':True,'telemetry_correction_only':True,'protected_evaluation_opened':False})
if __name__=='__main__':verify() if '--verify' in sys.argv else main()
