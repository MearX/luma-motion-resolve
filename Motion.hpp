#pragma once
#include "Mesh.hpp"
namespace luma {
inline float ramp(float first,float last,float x){
    float t=std::clamp((x-first)/(last-first),0.f,1.f);
    return t*t*(3-2*t);
}
inline float span(const Mesh &m){
    return std::max(simd_distance(m.p[234],m.p[454]),.71f*simd_distance(m.p[10],m.p[152]));
}
inline P plane(const Mesh &m){
    P e=simd_normalize(m.p[263]-m.p[33]);
    P v=simd_normalize(m.p[10]-m.p[152]);
    P x=e+.65f*spin(v);
    return simd_normalize(x);
}
inline P anchor(const Mesh &m){
    // The forehead and chin travel horizontally with yaw. Use the cheek midpoint
    // for part of the horizontal coordinate to keep the skull center steadier.
    P c=(m.p[10]+m.p[152])*.5f,x=plane(m);
    P cheeks=(m.p[234]+m.p[454])*.5f;
    return c+x*simd_dot(cheeks-c,x)*(.31f+.38f*m.turn);
}
inline void pose(Mesh& m){
    // Relative Z uses the same units as projected X. Combine several bilateral
    // baselines so a partially occluded eye cannot decide the whole pose.
    auto sine=[&](int i,int j){
        float z=m.depth[j]-m.depth[i];
        return z/sqrtf(simd_length_squared(m.p[j]-m.p[i])+z*z+1e-6f);
    };
    float z=.4f*sine(234,454)+.32f*sine(33,263)+.28f*sine(127,356);
    float nose=simd_dot(m.p[1]-(m.p[234]+m.p[454])*.5f,plane(m))/span(m);
    m.yaw=std::clamp(z*.78f+std::clamp(nose*1.46f,-1.f,1.f)*.22f,-1.f,1.f);
    m.turn=ramp(.13f,.92f,fabsf(m.yaw));
    // Relative chin to forehead depth and shortening of the lower face.
    float dy=simd_distance(m.p[10],m.p[152]);
    float pitch=(m.depth[152]-m.depth[10])/std::max(1.f,dy);
    float lower=simd_dot(m.p[152]-m.p[1],spin(plane(m)))/dy;
    m.tilt=std::max(ramp(.17f,.72f,pitch),ramp(.0f,.19f,.32f-lower));
}
inline float matchCost(const Mesh& a,const Mesh& b){
    float s=std::max(span(a),span(b));
    float zoom=std::abs(span(a)-span(b))/s;
    float cost=simd_distance(anchor(a),anchor(b))/s;
    if(cost>.55f||zoom>.28f||simd_dot(plane(a),plane(b))<.67f)return 10;
    return cost+zoom*.65f;
}
inline void stabilize(Mesh &m,const Mesh& old,float power){
    // Least-squares 2D similarity on the rigid upper face. Do not learn
    // head motion from the mouth or chin when somebody is speaking.
    constexpr int pins[]={10,67,297,127,356,234,454,6,168,33,263,133,362};
    P l={},r={};for(int i:pins){l+=old.p[i];r+=m.p[i];}
    l/=float(std::size(pins));r/=float(std::size(pins));
    float xx=0,xy=0,energy=0;
    for(int i:pins){
        P a=old.p[i]-l,b=m.p[i]-r;
        xx+=simd_dot(a,b);xy+=simd_dot(spin(a),b);energy+=simd_dot(a,a);
    }
    if(energy<1)return;
    xx/=energy;xy/=energy;
    float s=span(m);
    float rotation=abs(xy),zoom=abs(hypotf(xx,xy)-1.f);
    float k=power*.95f*(1.f-ramp(.004f,.046f,zoom+rotation*.48f));
    xx=xx*(1-k)+k;xy*=1-k;
    P slide=(l-r)*(.68f*power*(1-ramp(.001f,.022f,simd_distance(l,r)/s)));
    for(int i=0;i<478;i++){
        P p=old.p[i]-l;
        P error=r+p*xx+spin(p)*xy-m.p[i];
        // Higher cutoff for large movements lets blinks and speech through.
        float q=simd_length(error)/(.024f*s);
        m.p[i]+=error*(.96f*power/(1+q*q))+slide;
    }
    float blend=power*(.96f-.69f*ramp(.025f,.30f,fabsf(m.yaw-old.yaw)));
    m.yaw+=(old.yaw-m.yaw)*blend;
    m.tilt+=(old.tilt-m.tilt)*blend;
    float turn=ramp(.13f,.92f,fabsf(m.yaw));
    float step=.20f+.20f*(1-power);
    m.turn=old.turn+std::clamp(turn-old.turn,-step,step);
    m.gain=std::min(1.f,old.gain+.17f);
    m.detail=std::min(1.f,old.detail+.21f);
}
struct Patch {
    std::array<unsigned char,128*128> gray{};
    Patch(const float* t){
        for(auto &v:gray){
            v=(unsigned char)std::clamp((1.f+.25f*t[0]+.625f*t[1]+.125f*t[2])*127.5f,0.f,255.f);t+=3;
        }
    }
    bool cut(const Patch& prior)const{
        int sum=0;for(int i=0;i<128*128;i+=3)sum+=abs(int(gray[i])-prior.gray[i]);
        return sum>33*(128*128/3);
    }
    // Local motion search is only used to re-seed a missed face. Reject
    // low-texture, unrelated or largely out-of-frame patches.
    bool track(const Patch& old,const Mesh& face,int w,int h,P& shift,float& cost) const{
        float ratio=128.f/std::max(w,h),scale=span(face)*ratio;
        P c=(anchor(face)-P{w*.5f,h*.5f})*ratio+63.5f;
        int rad=std::clamp(int(scale*.40f),4,28),search=std::clamp(int(.27f*scale),3,10);
        int cx=lroundf(c.x),cy=lroundf(c.y);
        float best=1e6f;P step={};float scores[21][21]{};
        if(scale<7.f)return false;
        for(int dy=-search;dy<=search;dy++)for(int dx=-search;dx<=search;dx++){
            int n=0,sad=0,lo=255,hi=0;
            for(int j=cy-rad;j<=cy+rad;j+=1+rad/14)for(int i=cx-rad;i<=cx+rad;i+=1+rad/14){
                if(unsigned(i)>=128||unsigned(j)>=128||unsigned(i+dx)>=128||unsigned(j+dy)>=128)continue;
                int a=old.gray[j*128+i],b=gray[(j+dy)*128+i+dx];
                lo=std::min(lo,a);hi=std::max(hi,a);sad+=abs(a-b);++n;
            }
            if(n<50||hi-lo<24)continue;
            float e=float(sad)/n+.14f*(abs(dx)+abs(dy));
            scores[dy+10][dx+10]=e;
            if(e<best){best=e;step=P{float(dx),float(dy)};}
        }
        // Quadratic fit around the best integer match prevents one coarse
        // preview pixel from becoming a multi-pixel step in the 4K output.
        if(best<26 && abs(step.x)<search&&abs(step.y)<search){
            int y=10+int(step.y),x=10+int(step.x);
            auto vertex=[&](float left,float right){
                if(left<best||right<best)return 0.f;
                return std::clamp(.5f*(left-right)/std::max(.01f,left+right-2*best),-.5f,.5f);
            };
            step+=P{vertex(scores[y][x-1],scores[y][x+1]),vertex(scores[y-1][x],scores[y+1][x])};
        }
        shift=step/ratio;cost=best;return best<26;
    }
};
}
