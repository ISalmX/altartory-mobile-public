"""Rescue retirement leaves historical access and station help available."""
from pathlib import Path
import plistlib
root=Path(__file__).resolve().parents[1]
s=(root/'AlTartoryEV/MainView.swift').read_text()
assert 'CustomerRequestComposer113(model:model,kind:"rescue")' not in s
assert 'CustomerRequestComposer113(model:model,kind:"help")' in s
assert 'GlassServiceTile117(title:"إنقاذ"' not in s
assert 'SportQuickLink(title:"إنقاذ وشحن متنقل"' not in s
assert 'guard kind == "help" || kind == "rating" else' in s
assert '"rescue":"طلب سابق · خدمة ملغاة"' in s
assert 'else if route == "customer-rescue" { NavigationStack { CustomerServices113(model:model) } }' in s
assert 'Text("طلبات الخدمة الملغاة").tag("rescue")' in s
assert '/customer/mobile/requests' in s and '/staff/service-center116' in s
# Later builds must preserve retirement while keeping app/extension versions aligned.
import re
project=(root/'AlTartoryEV.xcodeproj/project.pbxproj').read_text()
versions=re.findall(r'CURRENT_PROJECT_VERSION = "([0-9]+)"',project)
app=plistlib.loads((root/'AlTartoryEV/Info.plist').read_bytes())
ext=plistlib.loads((root/'AlTartoryLive113/Info.plist').read_bytes())
assert len(versions)==4 and len(set(versions))==1
assert versions[0]==app['CFBundleVersion']==ext['CFBundleVersion']
assert int(versions[0])>=126
assert app['CFBundleShortVersionString']==ext['CFBundleShortVersionString']
print('PASS: rescue retired, help/history retained, app and extension build versions match')
