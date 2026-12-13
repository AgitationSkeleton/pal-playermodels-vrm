from pathlib import Path
import os,shutil
def executable():
 for p in [shutil.which('openssl'),Path(os.environ.get('ProgramFiles',''))/'Git/usr/bin/openssl.exe']:
  if p and Path(p).is_file():return str(p)
 raise RuntimeError('OpenSSL is required on PATH.')
