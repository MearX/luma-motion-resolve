#include "Motion.hpp"
#include <cassert>
#include <cstdio>
using namespace luma;

static Mesh frontal(){
    Mesh m{};
    m.p[33]={-78,0}; m.p[263]={78,0}; m.p[133]={-29,0}; m.p[362]={29,0};
    m.p[234]={-140,45}; m.p[454]={140,45};
    m.p[10]={0,-110}; m.p[1]={0,79}; m.p[13]={0,137}; m.p[14]={0,140};
    m.p[6]={0,32}; m.p[4]={0,71}; m.p[195]={0,44}; m.p[5]={0,60};
    for(int i:{152,148,377,176,400})m.p[i]={0,221};
    return m;
}
static void checkChinEdge(){
    // Skin above row 208, neck shadow below. Simulate both directions
    // of mesh error, a partial obstruction and a featureless frame.
    Window win{{128,128},{256,0}};
    std::vector<float> img(256*256*3,.65f);
    Mesh m=frontal();
    for(auto &p:m.p)p=p*.5f+P{128,98};
    m.p[17]={128,176};
    auto setChin=[&](float y){
        int x=100;
        for(int i:{176,148,152,377,400}){
            m.p[i]={float(x),y};
            x+=14;
        }
    };
    setChin(198);
    measureChin(m,win,img.data());
    assert(m.chinTrust==0);
    for(int y=208;y<256;y++)for(int x=0;x<120;x++)
        for(int c=0;c<3;c++)img[3*(y*256+x)+c]=.32f;
    measureChin(m,win,img.data());
    assert(m.chinTrust==0);
    std::fill(img.begin()+3*208*256,img.end(),.32f);
    for(float y:{196.f,208.f,220.f}){
        setChin(y);
        measureChin(m,win,img.data());
        assert(m.chinTrust>.85f && fabsf(m.chinEdge.y-207.5f)<2.f);
        assert(m.p[152].y==y);
    }
    m.turn=.9f;
    measureChin(m,win,img.data());
    assert(m.chinTrust==0);
    m.turn=0;setChin(255);
    measureChin(m,win,img.data());
    assert(m.chinTrust==0);
    puts("Chin edge: drift, asymmetry, flat light, crop boundary and profile passed");
}

static void checkDynamics(){
    auto ref=frontal();
    ref.p[50]=ref.p[205]={-56,30};ref.p[280]=ref.p[425]={56,30};
    std::vector<float> img(256*256*3);
    for(int i=0;i<256*256;++i){
        img[i*3]=.73f;img[i*3+1]=.62f;img[i*3+2]=.54f;
    }
    measureCheeks(ref,{{0,0},{480,0}},img.data());
    assert(ref.cheekTone[0].w>.98f && ref.cheekTone[1].w>.98f);
    Mesh m=ref;
    m.p[50].x+=1.f;
    m.cheekTone[0].x+=.01f;
    auto off=m;
    stabilize(off,ref,0);
    assert(off.p[50].x==m.p[50].x && off.cheekTone[0].x==m.cheekTone[0].x);
    stabilize(m,ref,.62f);
    assert(fabsf(m.p[50].x-ref.p[50].x)<.34f);
    assert(fabsf(m.cheekTone[0].x-ref.cheekTone[0].x)<.005f);
    auto change=ref;
    change.cheekTone[0].x=.4f;change.cheekTone[1]={};
    stabilizeCheeks(change,ref,1);
    assert(change.cheekTone[0].x==.4f && change.cheekTone[1].w==0);
    change=off;change.yaw=.3f;
    stabilizeCheeks(change,ref,1);
    assert(change.cheekTone[0].x==off.cheekTone[0].x);
    puts("Cheek jitter, lighting, invalid reference, turn and zero stability passed");
}
int main(){
    checkDynamics();
    checkChinEdge();
    auto prior=frontal();
    prior.p[2]={0,82};prior.chinTrust=1;prior.chinEdge={0,236};
    auto missing=prior;
    missing.chinTrust=0;missing.chinEdge={};
    auto offEdge=missing;
    stabilizeChin(offEdge,prior,0);
    assert(offEdge.chinTrust==0);
    for(auto& point:missing.p)point+=P{4,6};
    stabilizeChin(missing,prior,.62f);
    assert(missing.chinTrust>.8f && missing.chinTrust<1);
    assert(fabsf(missing.chinEdge.y-242)<.01f);
    auto recovered=prior;
    stabilizeChin(recovered,missing,.62f);
    assert(recovered.chinTrust>missing.chinTrust && recovered.chinTrust<1);
    auto cut=prior;
    cut.chinTrust=0;
    for(auto& point:cut.p)point+=P{500,0};
    stabilizeChin(cut,prior,.62f);
    assert(cut.chinTrust==0);
    puts("Chin continuity: occlusion, recovery, cut and zero stability passed");
    Mesh ref=frontal(),bad=ref;
    for(int i:{152,148,377,176,400})bad.p[i].y+=48;
    for(int i:{13,14})bad.p[i].y+=16;
    assert(chinRisk(bad)>.75f && chinRisk(ref)==0);
    auto a=trackingWindow(bad),b=trackingWindow(ref);
    assert(simd_distance(a.axis,b.axis)<.01f && simd_distance(a.center,b.center)<.01f);
    auto off=bad;
    stabilize(off,ref,0);
    assert(off.p[152].y==bad.p[152].y);
    auto recaptured=ref;
    stabilize(recaptured,bad,.62f);
    assert(fabs(recaptured.p[152].y-ref.p[152].y)<3);
    stabilize(bad,ref,.62f);
    printf("48px injected chin error -> %.2fpx\n",bad.p[152].y-ref.p[152].y);
    assert(fabs(bad.p[152].y-ref.p[152].y)<5);
    assert(fabs(bad.p[13].y-ref.p[13].y)<5);
    auto talk=ref;
    talk.p[14].y+=36;
    for(int i:{152,148,377,176,400})talk.p[i].y+=30;
    stabilize(talk,ref,.62f);
    assert(talk.p[152].y-ref.p[152].y>27 && talk.p[14].y-ref.p[14].y>33);
    auto move=ref;
    for(auto& p:move.p)p+=P{20,31};
    stabilize(move,ref,.62f);
    assert(simd_distance(move.p[152],ref.p[152]+P{20,31})<.01f);
    puts("Tracking checks passed");
}
