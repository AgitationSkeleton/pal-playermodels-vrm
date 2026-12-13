package.path='mod/PalPlayerModels/Scripts/?.lua;'..package.path
local Menu=require('menu')
local root='build/tests/menu';os.execute('mkdir "'..root..'" 2>nul')
local id=string.rep('a',64)
local f=assert(io.open(root..'/menu-catalog.tsv','w'));f:write(id,'\tValid Model\tLocal\n','../escape\tBad\tLocal\n');f:close()
local rows=Menu.read_catalog(root);assert(#rows==1 and rows[1].id==id)
local clears=0;Menu.config={RuntimeRoot=root};Menu.renderer={clear_all=function()clears=clears+1 end,failed={bad=true},paused=true,counter=99};Menu.log=function()end
Menu.select(rows[1]);assert(clears==1 and not Menu.renderer.paused and next(Menu.renderer.failed)==nil and Menu.renderer.counter==0)
f=assert(io.open(root..'/local.txt'));assert(f:read('*l')==id);f:close()
Menu.select({id='',name='Original'});f=assert(io.open(root..'/local.txt'));assert(f:read('*l')=='');f:close()
assert(Menu.catalog_changed());assert(not Menu.catalog_changed())
f=assert(io.open(root..'/menu-catalog.tsv','w'));f:write(string.rep('x',65537));f:close();assert(#Menu.read_catalog(root)==0)
local old={IsValid=function()return true end,IsVisible=function()return false end,GetFullName=function()return 'WBP_MenuESC_C /Engine/Transient.OldPause' end}
local fresh={IsValid=function()return true end,IsVisible=function()return true end,GetFullName=function()return 'WBP_MenuESC_C /Engine/Transient.NewPause' end}
Menu.pause=old;Menu.panel=nil;Menu.clock=0
FindAllOf=function()return {old,fresh}end
local attached=nil;Menu.attach=function(pause)attached=pause end
Menu.tick();assert(attached==fresh,'A valid hidden old widget must not block the new menu')
local missing_launcher={IsValid=function()return true end,GetParent=function()return nil end}
Menu.pause=fresh;Menu.launcher=missing_launcher;Menu.clock=0;attached=nil;Menu.tick();assert(attached==fresh,'A detached launcher must be recreated')
Menu.pending=fresh;Menu.pause=old;Menu.clock=1;attached=nil;Menu.tick();assert(attached==fresh,'New pause instances must attach without polling delay')
print('Menu catalog, selection and pause replacement checks passed.')
