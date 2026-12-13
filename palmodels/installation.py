"""Locate the user's Workshop root without a developer-machine path."""
from pathlib import Path
import os

def workshop_from_settings(path):
    raw=path.read_bytes()
    text=raw.decode('utf-16') if raw.startswith((b'\xff\xfe',b'\xfe\xff')) else raw.decode('utf-8-sig')
    for line in text.splitlines():
        key,sep,value=line.partition('=')
        if sep and key.strip().lower()=='workshoprootdir':
            candidate=Path(value.strip().strip('"'))
            if candidate.is_absolute():return candidate
    return None

def find_workshop(root):
    root=Path(root).resolve()
    for parent in (root,*root.parents):
        settings=parent/'PalModSettings.ini'
        if parent.name.lower()=='mods' and settings.is_file():
            found=workshop_from_settings(settings)
            if found:return found
    for parent in root.parents:
        if parent.name.lower()=='steamapps':return parent/'workshop/content/1623730'
    if os.name=='nt':
        import winreg
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER,r'Software\Valve\Steam')as key:
                steam=Path(winreg.QueryValueEx(key,'SteamPath')[0])
                return steam/'steamapps/workshop/content/1623730'
        except OSError:pass
    return root/'workshop' # Explicit --workshop remains available.
