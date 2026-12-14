#!/usr/bin/env python3
"""Merge i18n/dict_*.txt into i18n/en.json (+ Android asset, iOS LangData.swift, website json)."""
import json,glob,re,sys
d={}
for f in sorted(glob.glob('i18n/dict_*.txt')):
    for l in open(f,encoding='utf-8'):
        if ' => ' in l:
            k,v=l.rstrip('\n').split(' => ',1); d[k.strip()]=v.strip()
d['اتصالات الماكينات وسجل الأوامر']='Machine connections and command log'
P=' \t.:؛،؟?!·-—'
extra={}
for k,v in list(d.items()):
    k2=k.rstrip(P); v2=v.rstrip(P)
    if k2 and k2!=k and k2 not in d: extra[k2]=v2
    k3=k.lstrip(P)
    if k3 and k3!=k and k3 not in d: extra[k3]=v
d.update(extra)
json.dump(d,open('i18n/en.json','w'),ensure_ascii=False)
json.dump(d,open('android/app/src/main/assets/en.json','w'),ensure_ascii=False)
js=json.dumps(d,ensure_ascii=False)
assert '"""#' not in js
open('AlTartoryEV/LangData.swift','w').write('// Generated from i18n/en.json (Arabic source text -> English). Do not edit by hand.\nlet stationEnglishJSON147 = #"""\n'+js+'\n"""#\n')
if len(sys.argv)>1:
    json.dump(d,open(sys.argv[1],'w'),ensure_ascii=False)
print(len(d))
