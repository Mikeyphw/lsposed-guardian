# Bounded protobuf decoder for just ConfigMetricsReportList -> event metric ->
# UiEventReported. Input is od -An -v -tu1 output, never text/byte substring matching.
# Times are boottime seconds; precision is sufficient for freshness, not identity.
function fail() { bad=1; exit 2 }
function varint(end,    v,m,i,b) {
    v=0; m=1
    for(i=0;i<10;i++) {
        if(p>=end) fail()
        b=a[p++]; v+=(b%128)*m
        if(b<128) return v
        m*=128
    }
    fail()
}
function fresh(t) {
    t=t/1000000000
    return t>=start && t>=now-30 && t<=now+1
}
# Kind-specific fields, all other wire fields skipped; malformed reports fail closed.
function msg(kind,end,    tag,f,w,v,len,stop,id,uid,metric,event,stamp,atom,ag,hit,cnt,i,t,hasuid,hasid) {
    while(p<end) {
        tag=varint(end); f=int(tag/8); w=tag%8
        if(f<1) fail()
        if(w==0) {
            v=varint(end)
            if(kind=="key" && f==1) {uid=v; hasuid++}
            if(kind=="key" && f==2) {id=v; hasid++}
            if(kind=="metric" && f==1) {metric=v; cnt++}
            if(kind=="ui" && f==1) {event=v; cnt++}
            if(kind=="event" && f==1) stamp=v
            if(kind=="aggregate" && f==2 && fresh(v)) hit=1
        } else if(w==2) {
            len=varint(end); stop=p+len
            if(len<0 || stop>end) fail()
            if(kind=="root" && f==1) {keyok=msg("key",stop); keys++}
            else if(kind=="root" && f==2) {if(msg("report",stop)) hit=1}
            else if(kind=="report" && f==1) {if(msg("metric",stop)) hit=1}
            else if(kind=="metric" && f==4) {if(msg("wrapper",stop)) hit=1}
            else if(kind=="wrapper" && f==1) {if(msg("event",stop)) hit=1}
            else if(kind=="event" && f==2) atom=msg("atom",stop)
            else if(kind=="event" && f==4) ag=msg("aggregate",stop)
            else if(kind=="aggregate" && f==1) atom=msg("atom",stop)
            else if(kind=="aggregate" && f==2) {while(p<stop) {t=varint(stop); if(fresh(t)) hit=1}}
            else if(kind=="atom" && f==90) atom=msg("ui",stop)
            p=stop
        } else if(w==1) p+=8
        else if(w==5) p+=4
        else fail()
        if(p>end) fail()
    }
    if(kind=="key") return hasuid==1 && hasid==1 && uid==0 && id==config
    if(kind=="ui") return cnt==1 && event==354
    if(kind=="atom") return atom
    if(kind=="event") return (atom && stamp>0 && fresh(stamp)) || ag
    if(kind=="aggregate") return atom && hit
    if(kind=="metric") return cnt==1 && metric==2 && hit
    return hit
}
{for(i=1;i<=NF;i++) {if($i !~ /^[0-9]+$/ || $i>255 || n>=1048576) fail(); a[++n]=$i+0}}
END {
    if(bad || !n || now<start) exit 2
    p=1; result=msg("root",n+1)
    if(bad || keys!=1 || !keyok) exit 2
    print result?"press":"idle"
}
