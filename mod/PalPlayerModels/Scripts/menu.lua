-- Pause-menu model selector. Catalog and model packages are data only.
local M={buttons={},rows={},clock=0}
local function valid(o)if not o then return false end;local ok,v=pcall(function()return o:IsValid()end);return ok and v end
local function prop(o,k)local ok,v=pcall(function()return o:GetPropertyValue(k)end);if ok then return v end end
local function widget(class,outer)
 local o=StaticConstructObject(StaticFindObject('/Script/UMG.'..class),outer,0,0,0,false,false)
 assert(valid(o),'Could not create '..class);return o
end
local function text(outer,value)
 local t=widget('TextBlock',outer);t:SetText(FText(value));t:SetAutoWrapText(true);t:SetPropertyValue('WrapTextAt',470)
 if M.font then t:SetFont({FontObject=M.font.FontObject,TypefaceFontName=M.font.TypefaceFontName,Size=22})end
 t:SetColorAndOpacity({SpecifiedColor={R=.82,G=.91,B=.94,A=1},ColorUseRule=0});return t
end
local function padding(n)return {Left=n,Top=n,Right=n,Bottom=n}end
function M.shutdown()
 for _,o in ipairs({M.launcher,M.panel})do if valid(o)then o:RemoveFromParent()end end
 M.buttons={};M.pause=nil;M.panel=nil;M.launcher=nil
end
function M.read_catalog(root)
 local f=io.open(root..'/menu-catalog.tsv','rb');local rows={};if not f then return rows end
 local data=f:read(65537);f:close();if #data>65536 then return rows end
 for line in data:gmatch('[^\r\n]+')do
  local id,name,origin=line:match('^([0-9a-f]+)\t([^\t]+)\t([^\t]+)$')
  if id and #id==64 and #name<=320 and #origin<=120 and #rows<128 then rows[#rows+1]={id=id,name=name,origin=origin}end
 end
 return rows
end
local row_style
function M.select(row)
 local f=assert(io.open(M.config.RuntimeRoot..'/local.txt','w'));f:write(row.id or '','\n');f:close()
 M.renderer.clear_all();M.renderer.paused=false;M.renderer.failed={};M.renderer.counter=0
 M.selected=row.id or '';M.log('menu_selected='..(row.id or 'original'))
 for _,entry in ipairs(M.rows)do entry.label:SetText(FText(entry.name));row_style(entry.button,entry.id==M.selected);entry.accent:SetBrushColor({R=.3,G=.85,B=.94,A=entry.id==M.selected and 1 or .15})end
end
local function brush(r,g,b,a)return {DrawAs=1,TintColor={SpecifiedColor={R=r,G=g,B=b,A=a},ColorUseRule=0},ImageSize={X=32,Y=32}}end
row_style=function(button,selected)
 button:SetStyle({Normal=selected and brush(.08,.25,.29,1) or brush(.025,.06,.075,.96),Hovered=brush(.10,.28,.32,1),Pressed=brush(.12,.38,.43,1),Disabled=brush(.03,.04,.05,.8),NormalPadding=padding(6),PressedPadding=padding(6)})
end
function M.add_button(o,callback)M.buttons[#M.buttons+1]={widget=o,callback=callback}end
function M.catalog_changed()
 local f=io.open(M.config.RuntimeRoot..'/menu-catalog.tsv','rb');local data=f and f:read(65537) or '';if f then f:close()end
 local changed=data~=M.catalog_data;M.catalog_data=data;return changed
end
function M.populate()
 M.list:ClearChildren();M.rows={};M.buttons={};for _,entry in ipairs(M.fixed_buttons or {})do M.buttons[#M.buttons+1]=entry end
 local rows={{id='',name='Palworld Character',origin='Original appearance'}}
 for _,r in ipairs(M.read_catalog(M.config.RuntimeRoot))do rows[#rows+1]=r end
 local f=io.open(M.config.RuntimeRoot..'/local.txt','r');M.selected=f and (f:read('*l') or '') or '';if f then f:close()end
 local library=StaticFindObject('/Script/Engine.Default__KismetRenderingLibrary')
 for _,row in ipairs(rows)do
  local button=widget('Button',M.outer);row_style(button,row.id==M.selected)
  local box=widget('HorizontalBox',M.outer);local content_slot=button:AddChild(box);content_slot:SetHorizontalAlignment(0);content_slot:SetVerticalAlignment(0)
  local strip=widget('Border',M.outer);strip:SetBrushColor({R=.3,G=.85,B=.94,A=row.id==M.selected and 1 or .15});local strip_size=widget('SizeBox',M.outer);strip_size:SetWidthOverride(3);strip_size:AddChild(strip);box:AddChildToHorizontalBox(strip_size)
  local portrait_size=widget('SizeBox',M.outer);portrait_size:SetWidthOverride(90);portrait_size:SetHeightOverride(120);local portrait_slot=box:AddChildToHorizontalBox(portrait_size);portrait_slot:SetPadding({Left=10,Top=0,Right=14,Bottom=0})
  local thumb=M.config.RuntimeRoot..'/thumbnails/'..row.id..'.png';local exists=io.open(thumb,'rb')
  if exists then
   exists:close();local texture=library:ImportFileAsTexture2D(M.pause,thumb)
   if valid(texture)then
    local pic=widget('Image',M.outer);pic:SetBrushFromTexture(texture,true);portrait_size:AddChild(pic)
   end
  end
  local names=widget('VerticalBox',M.outer);local title=text(M.outer,row.name)
  names:AddChildToVerticalBox(title);local origin=text(M.outer,row.origin)
  if M.font then origin:SetFont({FontObject=M.font.FontObject,TypefaceFontName=M.font.TypefaceFontName,Size=16})end
  origin:SetColorAndOpacity({SpecifiedColor={R=.45,G=.65,B=.70,A=1},ColorUseRule=0});names:AddChildToVerticalBox(origin)
  local slot=box:AddChildToHorizontalBox(names);slot:SetSize({SizeRule=1,Value=1});slot:SetPadding(padding(8));slot:SetVerticalAlignment(2)
  local slot=M.list:AddChild(button);pcall(function()slot:SetPadding(padding(4))end)
  M.rows[#M.rows+1]={id=row.id,name=row.name,label=title,button=button,accent=strip};M.add_button(button,function()M.select(row)end)
 end
end
local function place(canvas,child,x,y,w,h)
 local slot=canvas:AddChildToCanvas(child);slot:SetAnchors({Minimum={X=1,Y=0},Maximum={X=1,Y=0}});slot:SetPosition({X=x,Y=y});slot:SetSize({X=w,Y=h});slot:SetZOrder(1000);return slot
end
function M.attach(pause)
 M.shutdown();M.pause=pause;M.outer=prop(pause,'WidgetTree');assert(valid(M.outer),'Pause widget tree unavailable')
 local root=prop(M.outer,'RootWidget');assert(valid(root) and root:IsA('/Script/UMG.CanvasPanel'),'Pause root is not a canvas')
 local template=prop(pause,'WBP_MenuESC_Button_S_Discord');assert(valid(template),'Discord menu button unavailable')
 local library=StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
 M.launcher=library:Create(pause,template:GetClass(),pause:GetOwningPlayer());assert(valid(M.launcher),'Could not create styled menu button')
 local title=prop(M.launcher,'Text_Main');assert(valid(title),'Styled menu label unavailable');M.font=prop(title,'Font');title:SetText(FText('Player Models'))
 local parent=template:GetParent();local original_slot=prop(template,'Slot')
 M.log('styled_launcher_parent='..parent:GetFullName()..' slot='..original_slot:GetFullName())
 if parent:IsA('/Script/UMG.CanvasPanel')then
  local slot=parent:AddChildToCanvas(M.launcher);slot:SetLayout(original_slot:GetLayout());local pos=original_slot:GetPosition();local size=original_slot:GetSize()
  slot:SetPosition({X=pos.X,Y=pos.Y+size.Y+12});slot:SetZOrder(1000)
 else
  local slot=parent:AddChild(M.launcher);pcall(function()slot:SetPadding({Left=0,Top=12,Right=0,Bottom=0})end)
 end
 M.panel=widget('Border',M.outer);M.panel:SetBrushColor({R=.012,G=.035,B=.045,A=.98});M.panel:SetPadding(padding(16));place(root,M.panel,-1000,145,810,740)
 local column=widget('VerticalBox',M.outer);M.panel:AddChild(column)
 local header=widget('HorizontalBox',M.outer);column:AddChildToVerticalBox(header)
 local heading=text(M.outer,'Player Models');local heading_slot=header:AddChildToHorizontalBox(heading);heading_slot:SetSize({SizeRule=1,Value=1});heading_slot:SetVerticalAlignment(2)
 local close=library:Create(pause,template:GetClass(),pause:GetOwningPlayer());prop(close,'Text_Main'):SetText(FText('Close'))
 local close_size=widget('SizeBox',M.outer);close_size:SetWidthOverride(130);close_size:SetHeightOverride(42);close_size:AddChild(close)
 local hslot=header:AddChildToHorizontalBox(close_size);hslot:SetPadding({Left=16,Top=0,Right=0,Bottom=14})
 local line=widget('Border',M.outer);line:SetBrushColor({R=.3,G=.8,B=.88,A=.7});local line_size=widget('SizeBox',M.outer);line_size:SetHeightOverride(2);line_size:AddChild(line);column:AddChildToVerticalBox(line_size)
 local options=widget('HorizontalBox',M.outer);column:AddChildToVerticalBox(options)
 M.option_labels={}
 for _,setting in ipairs({{key='ShowClothing',title='Clothing'},{key='UseSourceSize',title='Source size'}})do
  local button=widget('Button',M.outer);row_style(button,false);local title=text(M.outer,'');button:AddChild(title)
  local slot=options:AddChildToHorizontalBox(button);slot:SetSize({SizeRule=1,Value=1});slot:SetPadding(padding(4))
  M.option_labels[setting.key]={label=title,title=setting.title}
  M.add_button(button,function()M.renderer.set_option(setting.key,M.config[setting.key]~=true);M.update_options()end)
 end
 M.update_options()
 M.list=widget('ScrollBox',M.outer);local slot=column:AddChildToVerticalBox(M.list);slot:SetSize({SizeRule=1,Value=1})
 M.add_button(M.launcher,function()M.open=not M.open;M.panel:SetVisibility(M.open and 0 or 1);if M.open and M.catalog_changed()then M.populate()end end)
 M.add_button(close,function()M.open=false;M.panel:SetVisibility(1)end)
 M.fixed_buttons={};for _,entry in ipairs(M.buttons)do M.fixed_buttons[#M.fixed_buttons+1]=entry end
 M.populate();M.catalog_changed();M.open=false;M.panel:SetVisibility(1);M.log('pause_model_menu_attached')
end
function M.update_options()
 for key,item in pairs(M.option_labels or {})do item.label:SetText(FText(item.title..': '..(M.config[key]==true and 'On' or 'Off')))end
end
function M.click()
 if not valid(M.pause) or not M.pause:IsVisible()then return end
 for _,entry in ipairs(M.buttons)do
  if valid(entry.widget) and entry.widget:IsHovered() and (entry.widget==M.launcher or M.open)then entry.callback();return end
 end
end
function M.init(config,renderer,log)
 M.config=config;M.renderer=renderer;M.log=log
 if config.CatalogWorkerScript and not _G.PPM_CATALOG_STARTED then
  local root=config.RuntimeRoot:gsub('/runtime/?$','')
  local script=config.CatalogWorkerScript
  assert(not script:find('["\r\n]') and not root:find('["\r\n]'),'Invalid catalog helper path')
  local result=os.execute('powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "'..script..'" -ProjectRoot "'..root..'"')
  _G.PPM_CATALOG_STARTED=result==true or result==0
  log('catalog_worker_start='..tostring(result))
 end
 _G.PPM_MENU_NEW=function(o)M.pending=o end
 if not _G.PPM_MENU_OBJECT_WATCH then
  local ok=pcall(NotifyOnNewObject,'/Game/Pal/Blueprint/UI/UserInterface/ESCMenu/WBP_MenuESC.WBP_MenuESC_C',function(o)if _G.PPM_MENU_NEW then _G.PPM_MENU_NEW(o)end end)
  _G.PPM_MENU_OBJECT_WATCH=ok
 end
 _G.PPM_MENU_CLICK=function()local ok,e=pcall(M.click);if not ok then log('menu_click_failed='..tostring(e))end end
 if not _G.PPM_MENU_KEY_REGISTERED then
  RegisterKeyBind(Key.LEFT_MOUSE_BUTTON,function()ExecuteInGameThread(function()if _G.PPM_MENU_CLICK then _G.PPM_MENU_CLICK()end end)end)
  _G.PPM_MENU_KEY_REGISTERED=true
 end
end
function M.tick()
 M.clock=M.clock+1
 if valid(M.pending) and M.pending~=M.pause and M.pending:IsVisible() and M.pending:GetFullName():find('/Engine/Transient')then
  local pending=M.pending;M.pending=nil;M.attach(pending);return
 end
 if valid(M.pause) and M.pause:IsVisible() and valid(M.launcher) and valid(M.launcher:GetParent())then
  if M.open and M.clock%60==1 and M.catalog_changed()then M.populate()end
  return
 end
 if valid(M.panel)then M.open=false;M.panel:SetVisibility(1)end
 if M.clock%3~=1 then return end
 -- Hidden but valid old instances must not prevent finding a newly created pause menu.
 for _,pause in ipairs(FindAllOf('WBP_MenuESC_C') or {})do
  if valid(pause) and pause:GetFullName():find('/Engine/Transient') and pause:IsVisible()then
   if pause~=M.pause or not valid(M.launcher) or not valid(M.launcher:GetParent())then M.attach(pause)end
   break
  end
 end
end
return M
