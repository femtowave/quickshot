#pragma once
#include "capture.h"
inline RECT box(int x,int y,int w,int h){return {x,y,x+w,y+h};}
inline int fit(int v,int lo,int hi){return std::clamp(v,lo,std::max(lo,hi));}
struct Selection {
    enum {New=0,Left=1,Top=2,Right=4,Bottom=8,Move=16,Idle=32};
    int drag=Idle;
    POINT start={},p={};
    RECT r={},before={};
    int w=0,h=0;
    void init(int x,int y,POINT pt){w=x;h=y;drag=Idle;r={};p=pt;}
    bool valid()const{return width(r)>0 && height(r)>0;}
    int hit(POINT pt,int d)const{
        if(!valid()) return New;
        RECT big=r; InflateRect(&big,d,d);
        if(!PtInRect(&big,pt))return New;
        int x=abs(pt.x-r.left)<=d?Left:abs(pt.x-r.right)<=d?Right:0;
        int y=abs(pt.y-r.top)<=d?Top:abs(pt.y-r.bottom)<=d?Bottom:0;
        return (x|y)?(x|y):Move;
    }
    void begin(POINT pt,int d){
        drag=hit(pt,d);p=start=pt;before=r;
        if(drag==New) r={};
    }
    void shift(int dx,int dy){
        OffsetRect(&r,fit(dx,-r.left,w-r.right),fit(dy,-r.top,h-r.bottom));
    }
    void update(POINT pt){
        p=pt;
        if(drag==Idle)return;
        if(drag==New){
            LONG x=fit(pt.x,0,w-1),y=fit(pt.y,0,h-1);
            r={std::min(start.x,x),std::min(start.y,y),std::max(start.x,x)+1,std::max(start.y,y)+1};
        }else{
            r=before;
            int dx=pt.x-start.x,dy=pt.y-start.y;
            if(drag==Move)shift(dx,dy);
            if(drag&Left) r.left=fit(r.left+dx,0,r.right-1);
            if(drag&Top) r.top=fit(r.top+dy,0,r.bottom-1);
            if(drag&Right) r.right=fit(r.right+dx,r.left+1,w);
            if(drag&Bottom) r.bottom=fit(r.bottom+dy,r.top+1,h);
        }
    }
    void end(POINT pt){
        update(pt);
        if(width(r)<2 || height(r)<2)r={};
        drag=Idle;
    }
};
