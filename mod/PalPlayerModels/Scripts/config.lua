-- Workshop build: resolve files relative to this installed module.
local source=debug.getinfo(1,'S').source:gsub('^@',''):gsub('\\','/')
local root=assert(source:match('^(.*)/Scripts/config%.lua$'),'Cannot locate Player Models installation')
local state=(os.getenv('LOCALAPPDATA') or (root..'/Service')):gsub('\\','/')..'/PalPlayerModels'
return {
 LogPath=state..'/runtime/adapter.log', RuntimeRoot=state..'/runtime',
 CatalogWorkerScript=root..'/Service/tools/start-catalog.ps1', RuntimeEnabled=true,
 AvatarScale=1, MaxAvatars=4, UpdateEveryFrame=true, UpdateMs=33,
 HideOriginal=true, ShowClothing=false, UseSourceSize=true,
 AllowMeshSwap=false, TargetMesh='',
}
