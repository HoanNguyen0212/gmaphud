"""Check distinct NAV_INTERCEPT strings without archiving their contents."""
import re, subprocess, sys, unicodedata
from pathlib import Path

samples=set()
for directory in sys.argv[2:]:
    for path in Path(directory).rglob('*.log'):
        if path.is_symlink() or not path.is_file():continue
        for m in re.finditer(rb'NAV_INTERCEPT[^\r\n]*?road="([^"\r\n]+)"',path.read_bytes()):
            s=unicodedata.normalize('NFC',m[1].decode('utf-8','strict')).strip()
            if s:samples.add(s)
inputs=sorted(samples)
assert inputs
run=subprocess.run([sys.argv[1]],input=('\n'.join(inputs)+'\n').encode(),capture_output=True,check=True)
results=run.stdout.decode('utf-8','strict').splitlines()
assert len(results)==len(inputs)
assert all('?' not in s and '\ufffd' not in s and len(s)<=21 for s in results)
print('NAV_INTERCEPT unique=%d over21_in=%d question_mark_in=%d outputs_nonempty=%d max_length=%d renderer_consistency=PASS' % (len(inputs),sum(len(s)>21 for s in inputs),sum('?' in s for s in inputs),sum(bool(s) for s in results),max(map(len,results))))
