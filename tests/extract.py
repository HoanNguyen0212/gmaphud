"""Extract numeric-only regression inputs from the three specified CMU snapshots."""
import re
from pathlib import Path
import sys

SELECT = {'083116':298, '100134':122, '165621':171}
ROW = re.compile(r'cmu_mono_ms=(\d+).*?RX: (LIMIT|NAV) (.*)')

def extract(path):
    rows = []
    for line in path.read_text(encoding='utf-8',errors='replace').splitlines():
        m=ROW.search(line)
        if not m: continue
        t, op, data=m.groups()
        if op=='LIMIT':
            rows.append((int(t),1,int(data),0))
            continue
        parts=data.split(maxsplit=2)
        icon,dist=map(int,parts[:2]);text=parts[2] if len(parts)>2 else ''
        sign=re.fullmatch(r'Max (\d+) km/h',text)
        if icon==12 and sign: kind,value=4,int(sign[1])
        elif icon==12 and text in ('Vào khu dân cư','Ra khu dân cư'):
            kind,value=(3 if text.startswith('Vào') else 19),0
        elif not icon and not dist and not text: kind,value=0,0
        else: raise ValueError('Unexpected message type: refusing ambiguous replay')
        rows.append((int(t),kind,value,dist))
    return rows

if __name__=='__main__':
    root=Path(sys.argv[1]);out=Path(sys.argv[2]);out.mkdir(exist_ok=True)
    for stamp,count in SELECT.items():
        candidates=list(root.rglob('diag-all-auto-usb-'+stamp+'.log'))
        data=[extract(f) for f in candidates]
        assert data and len(data[0])==count and all(x==data[0] for x in data)
        (out/(stamp+'.rx')).write_text(''.join('%d %d %d %d\n'%row for row in data[0]),encoding='ascii')
        print(stamp,count,'RX')
