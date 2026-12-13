package.path='mod/PalPlayerModels/Scripts/?.lua;'..package.path
local R=require('renderer');local saved=os.clock;local now=0;os.clock=function()return now end
local pawn={IsValid=function()return true end,GetFullName=function()return 'Player'end};local state={pawn=pawn}
_G.PPM_FACE_EVENTS={Player={eye=5,talking=true}}
assert(R.face_context(state)=='talk_happy','Speech erased the happy eye expression')
now=.15;assert(R.face_context(state)=='happy','Speech did not close the mouth periodically')
_G.PPM_FACE_EVENTS.Player.blink_until=1;now=.25;assert(R.face_context(state)=='blink_talk_happy','Blink erased speech or emotion')
_G.PPM_FACE_EVENTS.Player={eye=2,talking=true};assert(R.face_context(state)=='sleep','Talking must not open sleeping eyes')
_G.PPM_FACE_EVENTS.Player={eye=6};state.can_blink=true;now=2;R.face_context(state);now=5.3
assert(R.face_context(state)=='blink_angry','Native timer fallback erased emotion')
_G.PPM_FACE_EVENTS.Player={eye=3};state.can_blink=false;assert(R.face_context(state)=='halfclose','HalfClose must not be treated as a permanent blink')
os.clock=saved;print('Speech cadence, emotion-preserving blinking and sleeping priority passed.')
