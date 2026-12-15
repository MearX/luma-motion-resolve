#pragma once
#include "Mesh.hpp"
#include <mutex>
#include <functional>
namespace luma {
#include "Shared.h"
struct FrameRef { void* pixels=nullptr; int pitch=0; };
// Presets are starting values for skin controls only. Never reshape the face.
inline Knobs portraitFinish(int n){
    Knobs a{};
    a.amount=1;a.split=.5f;a.feather=.5f;
    a.velvet=.18f;a.grain=.91f;a.spot=.32f;a.neckSpot=.23f;
    a.shine=.21f;a.unify=.19f;a.milk=.04f;a.neckBlend=.38f;
    a.evenness=.24f;a.deYellow=.12f;a.valley=.06f;a.fold=.08f;a.forehead=.08f;
    if(n==1){
        a.velvet=.36f;a.grain=.84f;a.spot=.48f;a.neckSpot=.36f;
        a.shine=.36f;a.unify=.32f;a.milk=.11f;a.neckBlend=.46f;
        a.evenness=.45f;a.deYellow=.22f;a.valley=.11f;a.fold=.19f;a.forehead=.21f;
        a.textureBoost=.12f;a.flush=.03f;
    }else if(n==2){
        a.velvet=.55f;a.grain=.68f;a.spot=.59f;a.neckSpot=.45f;
        a.shine=.42f;a.unify=.46f;a.milk=.26f;a.neckBlend=.55f;
        a.evenness=.56f;a.deYellow=.30f;a.valley=.18f;a.fold=.25f;a.forehead=.28f;
        a.flush=.08f;
    }
    return a;
}
struct Options {
    std::function<FrameRef(int)> neighbour;
    int quality=0,view=0,target=0;
    float steady=.62f;
    Knobs k=portraitFinish(0);
};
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
