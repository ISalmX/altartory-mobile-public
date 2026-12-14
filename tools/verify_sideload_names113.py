#!/usr/bin/env python3
from pathlib import Path
import plistlib,re
root=Path(__file__).resolve().parents[1]
for name in ('AlTartoryEV/Info.plist','AlTartoryLive113/Info.plist'):
    p=plistlib.loads((root/name).read_bytes())
    display=p.get('CFBundleDisplayName','')
    assert re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9 ]{0,49}',display), (name,display)
print('PASS: main app and Live Activity names are nonempty ASCII for AltStore registration')
