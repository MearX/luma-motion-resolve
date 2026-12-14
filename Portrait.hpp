#pragma once
#include "Mesh.hpp"
#include <mutex>
#include <functional>
namespace luma {
#include "Shared.h"
struct FrameRef { void* pixels=nullptr; int pitch=0; };
struct Options {
    std::function<FrameRef(int)> neighbour;
    int quality=0,view=0,target=0;
    float steady=.62f;
    Knobs k={1,.48,.68,.44,.45,.14,.07,.18,.32,.36,
            .13,0,0,.15,0,0,0,0,0,
            .07,.12,0,0,0,.05,0,0,.5,.32,0};
};
inline void look(Options &o,int n){
    o.k=Options{}.k;
    auto &a=o.k;
    if(n==1){ a.forehead=.22;a.unify=.30;a.valley=.18; a.velvet=.26;a.grain=.9;a.milk=.05;a.flush=0;a.taper=0;a.iris=0;a.curve=0;a.lip=0;a.fold=.19;a.spot=.37; }
    if(n==2){ a.valley=.48; a.velvet=.68;a.grain=.54;a.milk=.31;a.flush=.23;a.plump=.35;a.fold=.5;a.forehead=.58;a.taper=.31;a.zygoma=.13;a.curve=.26;a.vee=.16;a.iris=.23;a.glint=.32;a.browInk=.15;a.lip=.23;a.spot=.62;a.unify=.54; }
    if(n==4){ a.taper=.16;a.curve=.10;a.scale=.06;a.iris=0;a.milk=.10;
        a.velvet=.32;a.grain=.82;a.unify=.48;a.spot=.28;a.plump=.49;a.valley=.72;a.fold=.56;
        a.forehead=.42;a.lip=0;a.flush=.025; }
    if(n==3){ a={};a.amount=1;a.split=.5;a.grain=.7; }
}
struct Result {int detected=0; bool reused=false; double scout=0,mesh=0; P center{};float span=0, yaw=0, tilt=0,gain=0,detail=0;int misses=0;};
struct Portrait {
    struct State;
    std::unique_ptr<State> impl;
    Portrait(std::string resources);
    ~Portrait();
    // A null queue denotes ordinary host memory. Pitches are signed pixels.
    Result render(void* queue,void* src,void* dst,int w,int h,int inPitch,int outPitch,double t,const Options& cfg,bool sync=false);
};
}
