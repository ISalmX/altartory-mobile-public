"""All payload/baseline checks finish before the first filesystem change."""
from pathlib import Path
from datetime import datetime,timezone
import argparse,hashlib,json,os,shutil
PACKAGE=Path(__file__).resolve().parent

def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None

def check(root):
 m=json.loads((PACKAGE/'manifest.json').read_text())
 for name,h in m['files'].items():
  if digest(PACKAGE/'files'/name)!=h['after']:raise RuntimeError('Corrupt payload: '+name)
  if digest(root/name) not in h['before']+[h['after']]:raise RuntimeError('Baseline differs: '+name+'; no files changed')
 for name,expected in m['guards'].items():
  if digest(root/name)!=expected:raise RuntimeError('Protected baseline differs: '+name+'; install 113 first or provide current snapshot')
 return m

def apply(root,backup=None):
 m=check(root);changes=[n for n,h in m['files'].items() if digest(root/n)!=h['after']]
 if not changes:return None
 backup=backup or root/'backups'/('before-116-services-'+datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
 backup.mkdir(parents=True,exist_ok=True);os.chmod(backup,0o700)
 new=[n for n in changes if not (root/n).exists()]
 (backup/'new-files.json').write_text(json.dumps(new));(backup/'changes.json').write_text(json.dumps(changes))
 for name in changes:
  if (root/name).exists():
   target=backup/name;target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(root/name,target)
 try:
  for name in changes:
   target=root/name;target.parent.mkdir(parents=True,exist_ok=True);temp=target.with_name(target.name+'.116-tmp')
   shutil.copy2(PACKAGE/'files'/name,temp);os.chmod(temp,0o644);os.replace(temp,target)
 except Exception:
  restore(root,backup);raise
 return backup

def restore(root,backup):
 for name in json.loads((backup/'changes.json').read_text()):
  if (backup/name).is_file():shutil.copy2(backup/name,root/name)
  else:(root/name).unlink(missing_ok=True)

if __name__=='__main__':
 p=argparse.ArgumentParser();p.add_argument('--root',type=Path,default=Path('/home/ubuntu/altartory-ev-v2'));p.add_argument('--check',action='store_true');p.add_argument('--backup-dir',type=Path);a=p.parse_args()
 try:
  check(a.root)
  if a.check:print('PASS: compatible with 113 plus optional 115; protected charging and wallet gate unchanged')
  else:print('Installed. Backup: '+str(apply(a.root,a.backup_dir) or 'already installed'))
 except RuntimeError as e:raise SystemExit('FAIL: '+str(e))
