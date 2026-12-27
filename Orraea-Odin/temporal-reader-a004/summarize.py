"""Aggregate after verification. Changed means at least one actual lie."""
from verify import policies,d,json
from hashlib import sha256
from pathlib import Path
import csv
r=json.loads((d/'report.json').read_text())
t=r['combined']
with (d/'comparison.csv').open('w',newline='') as f:
    w=csv.writer(f)
    fields=list(t['a003_clean'])
    w.writerow(['policy','cohort',*fields])
    for cohort in ['clean','unknown','detectable','equivalent','mixed','rare','crossed','constant','odd_loss',
                   'transient_changed','stuck_changed','mimic_changed']:
        for policy in policies:
            a=t[policy+'_'+cohort]
            assert a['harm']==0
            w.writerow([policy,cohort,*[a[k] for k in fields]])
for policy in policies:
    assert not t[policy+'_clean']['alarms']
for pol in ['safe_full','safe_three']:
    for case in ['stuck_changed','transient_changed']:
        assert not t[pol+'_'+case]['misleading']
for name in ['original','challenge']:
    for prev,n in [('pilot',6),('distinct',8)]:
        pre=json.loads((d/prev/'report.json').read_text())[name]['counts']
        curr=r[name]['counts']
        assert all(curr[k]==v for k,v in pre.items())
usage=[]
for stage in ['pilot','distinct','.']:
    usage.extend(json.loads((d/stage/'usage.json').read_text()))
summary=dict(status='proposed',qualification='HOLD',quiet='QUIET_HOST_BLOCKED',
             verified_rows=sum(r[n]['rows'] for n in ['original','challenge']),
             checks=['independent replay','a003 clean parity','prior arm aggregate parity','no answer damage'],
             native_processes=len(usage),native_cpu_seconds=sum(x['cpu_s'] for x in usage),
             runtime_peak_ws=max(x['peak_ws'] for x in usage if x['name']!='compile'),
             metrology='Successful builds and native runs across three stages only. Initial compiler error and Python excluded.',
             binary=sha256((d/'audit-reader.exe').read_bytes()).hexdigest())
(d/'receipt.json').write_text(json.dumps(summary,indent=2))
print(summary)

