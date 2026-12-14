from pathlib import Path
from datetime import datetime,timezone
import hashlib,json,shutil,os,sys
package=Path(__file__).resolve().parent;root=Path('/home/ubuntu/altartory-ev-v2')
manifest=json.loads((package/'manifest.json').read_text())
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None
for name,h in manifest.items():
 if digest(package/'files'/name)!=h['after']:raise SystemExit('FAIL: corrupt payload '+name)
 if digest(root/name) not in (h['before'],h['after']):raise SystemExit('FAIL: baseline differs for '+name+'; no changes made')
# The audited start gate must remain the same. Never silently overwrite charging rules.
if digest(root/'accounting.py')!=digest(package/'start_gate_baseline.py'):raise SystemExit('FAIL: charging gate baseline differs; no changes made')
if '--check' in sys.argv:print('PASS: compatible; queue metadata only; start gate unchanged');raise SystemExit(0)
changes=[n for n,h in manifest.items() if digest(root/n)!=h['after']]
if not changes:print('Already installed');raise SystemExit(0)
backup=root/'backups'/('before-113-mobile-experience-'+datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'));backup.mkdir(parents=True)
(backup/'new-files.json').write_text(json.dumps([n for n in changes if not (root/n).exists()]))
for name in changes:
 if (root/name).exists():
  d=backup/name;d.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(root/name,d)
try:
 for name in changes:
  target=root/name;target.parent.mkdir(parents=True,exist_ok=True);tmp=target.with_name(target.name+'.113-tmp');shutil.copy2(package/'files'/name,tmp);os.chmod(tmp,0o644);os.replace(tmp,target)
except Exception:
 for name in changes:
  if (backup/name).exists():shutil.copy2(backup/name,root/name)
  elif manifest[name]['before'] is None:(root/name).unlink(missing_ok=True)
 raise
print('Installed. Backup: '+str(backup))
