#!/usr/bin/env python3
"""Add navigation assets only; never replace business scripts or database files."""
from pathlib import Path
import argparse, datetime, hashlib, json, os, shutil, tempfile
ROOT=Path(__file__).resolve().parent
NAMES=('navigation128.js','navigation128.css')
TARGETS=('index.html','update108.js','update108.css')
MARKER=b'/* navigation128:append */'
def digest(data):return hashlib.sha256(data).hexdigest()
def atomic(path,data,mode=0o644):
 fd,tmp=tempfile.mkstemp(prefix='.navigation128-',dir=path.parent)
 try:
  with os.fdopen(fd,'wb') as f:f.write(data);f.flush();os.fsync(f.fileno())
  os.chmod(tmp,mode);os.replace(tmp,path)
 finally:
  if os.path.exists(tmp):os.unlink(tmp)
def validate(site):
 static=site/'static';idx=static/'index.html'
 if not idx.is_file() or idx.is_symlink():raise ValueError('Missing regular static/index.html')
 html=idx.read_text();app=(static/'app.js').read_text()
 for token in ['id="navigation"','id="content"','id="menu-button"']:
  if token not in html:raise ValueError('Unsupported current HTML hook: '+token)
 for token in ['const pages=','const renderers=','async function load(']:
  if token not in app:raise ValueError('Unsupported current app.js: '+token)
 if html.count('</head>')!=1 or html.count('</body>')!=1:raise ValueError('Ambiguous HTML structure')
 hashes=json.loads((ROOT/'payload-sha256.json').read_text())
 for name in NAMES:
  data=(ROOT/'files'/name).read_bytes()
  if digest(data)!=hashes[name]:raise ValueError('Payload integrity: '+name)
  path=static/name
  if path.is_symlink() or (path.exists() and path.read_bytes()!=data):raise ValueError('Existing navigation asset differs: '+name)
 for name in TARGETS:
  if not (static/name).is_file() or (static/name).is_symlink():raise ValueError('Missing regular navigation asset: '+name)
 for name in ('update108.js','update108.css'):
  if html.count('/'+name)!=1:raise ValueError('Existing served navigation reference is missing or ambiguous: '+name)
 installed=MARKER in (static/'update108.js').read_bytes()
 for target,source in zip(TARGETS[1:],NAMES):
  data=(static/target).read_bytes();has=MARKER in data
  if has!=installed:raise ValueError('Partial navigation installation')
  if has and not data.endswith(MARKER+b'\n'+(ROOT/'files'/source).read_bytes()):raise ValueError('Installed navigation append differs')
 if installed and html.count('navigation128=128-r1')!=2:raise ValueError('Installed navigation cache references differ')
 return static,idx,html,installed

def install(site):
 static,idx,html,installed=validate(site)
 if installed:return None
 backup=site/'backups'/('before-128-navigation-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
 backup.mkdir(parents=True,mode=0o700)
 originals={name:(static/name).read_bytes() for name in TARGETS}
 for name,data in originals.items():
  if data is not None:shutil.copy2(static/name,backup/name)
 # Append to the already-served UI assets: no new API routes or inline scripts/CSP exceptions.
 import re
 updated=html
 for name in TARGETS[1:]:
  updated=re.sub(r'(/'+re.escape(name)+r')(?:\?[^"\s>]*)?',lambda m:m[0]+('&' if '?' in m[0] else '?')+'navigation128=128-r1',updated)

 try:
  for target,source in zip(TARGETS[1:],NAMES):atomic(static/target,originals[target]+b'\n'+MARKER+b'\n'+(ROOT/'files'/source).read_bytes())
  atomic(idx,updated.encode(),idx.stat().st_mode&0o777)
  (backup/'receipt.json').write_text(json.dumps({'static':str(static),'installed_index_sha256':digest(idx.read_bytes()),'installed_sha256':{name:digest((static/name).read_bytes()) for name in TARGETS}}))
 except BaseException:
  for name,data in originals.items():
   if data is None:(static/name).unlink(missing_ok=True)
   else:atomic(static/name,data)
  raise
 return backup

def rollback(site,backup):
 static=site/'static';r=json.loads((backup/'receipt.json').read_text())
 if str(static)!=r['static']:raise ValueError('Backup site mismatch')
 for name,sha in r['installed_sha256'].items():
  if digest((static/name).read_bytes())!=sha:raise ValueError('A file changed since update; refusing to overwrite later edits: '+name)
 for name in TARGETS:atomic(static/name,(backup/name).read_bytes())


if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--site',type=Path,default=Path('/home/ubuntu/altartory-ev-v2'));g=p.add_mutually_exclusive_group(required=True);g.add_argument('--check',action='store_true');g.add_argument('--install-files',action='store_true');g.add_argument('--rollback',type=Path);a=p.parse_args();site=a.site.resolve()
 try:
  if a.check:validate(site);print('PASS: additive navigation hooks compatible; business scripts remain untouched')
  elif a.rollback:rollback(site,a.rollback.resolve());print('RESTORED')
  else:
   b=install(site);print(str(b) if b else 'ALREADY_INSTALLED')
 except (ValueError,OSError) as e:raise SystemExit('STOP: '+str(e))
