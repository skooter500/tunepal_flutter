// Extracted unmodified from abc2svg 1.22.1 snd-1.js (ToAudio and play_next).
// Copyright (C) Jean-Francois Moine - LGPL-3.0-or-later
function ToAudio(){return{add:function(first,voice_tb,cfmt){var toaud=this,C=abc2svg.C,p_time=0,abc_time=0,play_fac=C.BLEN/4*120/60,i,n,dt,d,v,s=first,rst=s,rst_fac,rsk=[],b_tim,b_typ,instr=[],chn=[]
function build_parts(first){var i,j,c,n,v,s=first,p=s.parts,st=[],r=""
for(i=0;i<p.length;i++){c=p[i]
switch(c){case'.':continue
case'(':st.push(r.length)
continue
case')':j=st.pop()
if(j==undefined)
j=r.length
continue}
if(c>='A'&&c<='Z'){j=r.length
r+=c
continue}
n=Number(c)
if(isNaN(n))
break
v=r.slice(j)
if(r.length+v.length*n>128)
continue
while(--n>0)
r+=v}
s.parts=r
s.p_s=[]
while(1){if(!s.ts_next){s.part1=first
break}
s=s.ts_next
if(s.part){s.part1=first
v=s.part.text[0]
for(i=0;i<first.parts.length;i++){if(first.parts[i]==v)
first.p_s[i]=s}}}}
function midi_start(){var v,p_v,c,i,ii
for(v=0;v<voice_tb.length;v++){p_v=voice_tb[v]
ii=p_v.instr||0
c=p_v.chn
if(c==undefined)
c=p_v.v<9?p_v.v:p_v.v+1
else if(c==9)
ii=(ii&~0x7f)|16384
if(p_v.midictl){for(i in p_v.midictl){switch(Number(i)){case 0:ii=(ii&0x3fff)|(p_v.midictl[i]<<14)
break
case 32:ii=(ii&0x1fc07f)|(p_v.midictl[i]<<7)
break}}}
if((ii&~0x7f)==16384)
c=9
chn[v]=c
instr[c]=ii}}
function do_block(s){var v=s.v,p_v=s.p_v,c=chn[v],co=c
switch(s.subtype){case"midichn":break
case"midictl":switch(s.ctrl){case 0:instr[c]=(instr[c]&0x3fff)|(s.val<<14)
break
case 32:instr[c]=(instr[c]&0x1fc07f)|(s.val<<7)
break}
if((instr[c]&~0x7f)==16384){instr[9]=instr[c]
chn[v]=c=9}
default:return
case"midiprog":instr[c]=(instr[c]&~0x7f)|s.instr
break}
if(s.chn==undefined)
return
chn[v]=s.chn
while(1){p_v=p_v.voice_down
if(!p_v)
break
v=p_v.v
if(chn[v]==undefined||chn[v]==co)
chn[v]=s.chn}}
function gen_grace(s){var g,i,n,t,d,s2,next=s.next
if(s.sappo){d=C.BLEN/16}else if((!next||next.type!=C.NOTE)&&s.prev&&s.prev.type==C.NOTE){d=s.prev.dur/2}else{d=next.dur/12
if(!(d&(d-1)))
d=next.dur/2
else
d=next.dur/3
if(s.p_v.key.k_bagpipe)
d/=2
next.time+=d
next.dur-=d}
n=0
for(g=s.extra;g;g=g.next)
n++
d/=n*play_fac
t=p_time
for(g=s.extra;g;g=g.next){g.ptim=t
g.pdur=d
g.chn=chn[s.v]
t+=d}}
function set_tempo(s){var i,d=0,n=s.tempo_notes.length
for(i=0;i<n;i++)
d+=s.tempo_notes[i]
return d*s.tempo/60}
function set_variant(s){var d,n=s.text.match(/[1-8]-[2-9]|[1-9,.]|[^\s]+$/g)
while(1){d=n.shift()
if(!d)
break
if(d[1]=='-')
for(i=d[0];i<=d[2];i++)
rsk[i]=s
else if(d>='1'&&d<='9')
rsk[Number(d)]=s
else if(d!=',')
rsk.push(s)}}
if(cfmt.chord){if(!abc2svg.chord){abc2svg.pwait=true
abc2svg.loadjs("chord-1.js",function(){toaud.add(first,voice_tb,cfmt)},function(){cfmt.chord=null
toaud.add(first,voice_tb,cfmt)})
return}
abc2svg.chord(first,voice_tb,cfmt)}
if(s.parts)
build_parts(s)
midi_start()
rst_fac=play_fac
while(s){if(s.noplay){s=s.ts_next
continue}
dt=s.time-abc_time
if(dt!=0){p_time+=dt/play_fac
abc_time=s.time}
s.ptim=p_time
if(s.part){rst=s
rst_fac=play_fac}
switch(s.type){case C.BAR:if(s.time!=b_tim){b_tim=s.time
b_typ=0}
if(s.text&&rsk.length>1&&s.text[0]!='1'){if(b_typ&1)
break
b_typ|=1
set_variant(s)
play_fac=rst_fac
rst=rsk[0]}
if(s.bar_type[0]==':'){if(b_typ&2)
break
b_typ|=2
s.rep_p=rst
if(rsk&&rst==rsk[0])
s.rep_v=rsk}
if(s.text){if(s.text[0]=='1'){if(b_typ&1)
break
b_typ|=1
s.rep_s=rsk=[rst]
if(rst.bar_type&&rst.bar_type.slice(-1)!=':')
rst.bar_type+=':'
set_variant(s)
rst_fac=play_fac}}else if(s.rbstop==2){if(s.bar_type.slice(-1)==':'){if(b_typ&4)
break
b_typ|=4}else{if(b_typ&8)
break
b_typ|=8}
rst=s
rst_fac=play_fac}
break
case C.BLOCK:do_block(s)
break
case C.GRACE:if(s.time==0&&abc_time==0){dt=0
if(s.sappo)
dt=C.BLEN/16
else if(!s.next||s.next.type!=C.NOTE)
dt=d/2
abc_time-=dt}
gen_grace(s)
break
case C.REST:case C.NOTE:d=s.dur
if(s.next&&s.next.type==C.GRACE){dt=0
if(s.next.sappo)
dt=C.BLEN/16
else if(!s.next.next||s.next.next.type!=C.NOTE)
dt=d/2
s.next.time-=dt
d-=dt}
d/=play_fac
s.pdur=d
v=s.v
break
case C.TEMPO:if(s.tempo)
play_fac=set_tempo(s)
break}
s=s.ts_next}
if(abc2svg.pwait){i=abc2svg.pwait
delete abc2svg.pwait
if(typeof i=="function")
i()}}}}
abc2svg.play_next=function(po){function do_tie(not_s,d){var i,s=not_s.s,C=abc2svg.C,v=s.v,end_time=s.time+s.dur,repv=po.repv
while(1){s=s.ts_next
if(!s||s.time>end_time)
break
if(s.type==C.BAR){if(s.rep_p){if(!po.repn){s=s.rep_p
end_time=s.time}}
if(s.rep_s){if(!s.rep_s[repv])
break
s=s.rep_s[repv++]
end_time=s.time}
while(s.ts_next&&!s.ts_next.dur)
s=s.ts_next
continue}
if(s.time<end_time||!s.ti2)
continue
i=s.notes.length
while(--i>=0){note=s.notes[i]
if(note.tie_s==not_s){d+=s.pdur/po.conf.speed
return note.tie_e?do_tie(note,d):d}}}
return d}
function set_ctrl(po,s2,t){var i,p_v=s2.p_v,tim=s2.time,s={subtype:"midictl",p_v:p_v,v:p_v.v,chn:p_v.chn}
for(i in p_v.midictl){s.ctrl=Number(i)
s.val=p_v.midictl[i]
po.midi_ctrl(po,s,t)}
for(s=p_v.sym;s&&s.time<=tim;s=s.next){if(s.subtype=="midictl")
po.midi_ctrl(po,s,t)
else if(s.subtype=='midiprog')
po.midi_prog(po,s)}
i=po.v_c[s2.v]
if(i==undefined)
po.v_c[s2.v]=i=s2.v<9?s2.v:s2.v+1
if(po.c_i[i]==undefined)
po.c_i[i]=0
po.p_v[s2.v]=true}
function play_cont(po){var d,i,st,m,note,g,s2,t,maxt,now,C=abc2svg.C,s=po.s_cur
function var_end(s){var i,s2,s3,a=s.rep_v||s.rep_s
ti=0
for(i=1;i<a.length;i++){s2=a[i]
if(s2.time>ti){ti=s2.time
s3=s2}}
for(s=s3;s!=po.s_end;s=s.ts_next){if(s.time==ti)
continue
if(s.rbstop==2)
break}
return s}
if(po.stop){if(po.onend)
po.onend(po.repv)
return}
while(s.noplay){s=s.ts_next
if(!s||s==po.s_end){if(po.onend)
po.onend(po.repv)
return}}
t=po.stim+s.ptim/po.conf.speed
now=po.get_time(po)
if(po.conf.new_speed){po.stim=now-(now-po.stim)*po.conf.speed/po.conf.new_speed
po.conf.speed=po.conf.new_speed
po.conf.new_speed=0
t=po.stim+s.ptim/po.conf.speed}
maxt=t+po.tgen
po.timouts=[]
while(1){if(!po.p_v[s.v])
set_ctrl(po,s,t)
switch(s.type){case C.BAR:s2=null
if(s.rep_p){po.repv++
if(!po.repn&&(!s.rep_v||po.repv<s.rep_v.length)){s2=s.rep_p
po.repn=true}else{if(s.rep_v)
s2=var_end(s)
po.repn=false}}
if(s.rep_s){s2=s.rep_s[po.repv]
if(s2){po.repn=false}else{s2=var_end(s)
if(s2==po.s_end)
break}}
if(s.bar_type.slice(-1)==':')
po.repv=1
if(s2){po.stim+=(s.ptim-s2.ptim)/po.conf.speed
s=s2
while(!s.dur)
s=s.ts_next
t=po.stim+s.ptim/po.conf.speed
break}
if(!s.part1){while(s.ts_next&&!s.ts_next.seqst){s=s.ts_next
if(s.part1)
break}
if(!s.part1)
break}
default:if(s.part1&&po.i_p!=undefined){s2=s.part1.p_s[++po.i_p]
if(s2){po.stim+=(s.ptim-s2.ptim)/po.conf.speed
s=s2
t=po.stim+s.ptim/po.conf.speed}else{s=po.s_end}
po.repv=1}
break}
if(s&&s!=po.s_end){switch(s.type){case C.BAR:break
case C.BLOCK:if(s.subtype=="midictl")
po.midi_ctrl(po,s,t)
else if(s.subtype=='midiprog')
po.midi_prog(po,s)
break
case C.GRACE:for(g=s.extra;g;g=g.next){d=g.pdur/po.conf.speed
for(m=0;m<=g.nhd;m++){note=g.notes[m]
po.note_run(po,g,note.midi,t+g.ptim-s.ptim,d)}}
break
case C.NOTE:case C.REST:d=s.pdur/po.conf.speed
if(s.type==C.NOTE){for(m=0;m<=s.nhd;m++){note=s.notes[m]
if(note.tie_s)
continue
po.note_run(po,s,note.midi,t,note.tie_e?do_tie(note,d):d)}}
if(po.onnote&&s.istart){i=s.istart
st=(t-now)*1000
po.timouts.push(setTimeout(po.onnote,st,i,true))
if(d>2)
d-=.1
setTimeout(po.onnote,st+d*1000,i,false)}
break}}
while(1){if(!s||s==po.s_end||!s.ts_next){if(po.onend)
setTimeout(po.onend,(t-now+d)*1000,po.repv)
po.s_cur=s
return}
s=s.ts_next
if(!s.noplay)
break}
t=po.stim+s.ptim/po.conf.speed
if(t>maxt)
break}
po.s_cur=s
po.timouts.push(setTimeout(play_cont,(t-now)*1000
-300,po))}
function get_part(po){var s,i,s_p
for(s=po.s_cur;s;s=s.ts_prev){if(s.parts){po.i_p=-1
return}
s_p=s.part1
if(!s_p||!s_p.p_s)
continue
for(i=0;i<s_p.p_s.length;i++){if(s_p.p_s[i]==s){po.i_p=i
return}}}}
get_part(po)
po.stim=po.get_time(po)+.3
-po.s_cur.ptim*po.conf.speed
po.p_v=[]
if(!po.repv)
po.repv=1
play_cont(po)}

