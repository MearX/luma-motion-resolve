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
// A bad chin estimate must not enlarge the next landmark crop. For frontal
// faces use eye corners and cheek width. Keep extra room for foreshortening.
inline Window trackingWindow(const Mesh& m){
    const P eyes=(m.p[33]+m.p[263])*.5f;
    const P x=simd_normalize(m.p[263]-m.p[33]);
    const float width=std::max(simd_distance(m.p[234],m.p[454]),.76f*span(m));
    const float profile=std::max(m.turn,m.tilt);
    const P axis=simd_normalize(x*(1-profile)+plane(m)*profile);
    const P center=eyes+spin(x)*(.185f*width)-x*(.13f*m.yaw*width);
    const P wide=anchor(m)+plane(m)*(.12f*span(m)*m.yaw);
    float size=std::max(1.76f*span(m),1.41f*simd_distance(m.p[10],m.p[152]));
    return {center*(1-profile)+wide*profile,axis*(1.60f*width*(1-profile)+size*profile)};
}

// Flag a stretched lower face for a second measurement. This is not a
// hard limit on face length. Discount an open mouth and profile views.
inline float chinRisk(const Mesh& m){
    const P down=spin(simd_normalize(m.p[263]-m.p[33]));
    const float gap=std::max(0.f,simd_dot(m.p[14]-m.p[13],down));
    float length=simd_dot(m.p[152]-m.p[1],down)-.78f*gap;
    float width=std::max(1.f,simd_distance(m.p[234],m.p[454]));
    return ramp(.565f,.69f,length/width)*(1-ramp(.14f,.50f,std::max(m.turn,m.tilt)));
}

// Sample the current landmark crop before it is reused. A real chin edge
// darkens across several columns. A lip, finger or isolated spot usually
// does not have that support. Keep this observation out of the pose filter.
inline void measureChin(Mesh& m,Window win,const float* rgb){
    m.chinTrust=0;
    float s=span(m),window=simd_length(win.axis);
    float frontal=1-ramp(.12f,.55f,std::max(m.turn,m.tilt));
    if(s<48 || window<1 || frontal<=0)return;
    P x=plane(m),down=spin(x),axis=win.axis/window;
    auto sample=[&](P p){
        P d=(p+.5f-win.center)*(256.f/window);
        P uv=P{simd_dot(d,axis),simd_dot(d,spin(axis))}+127.5f;
        if(!(uv.x>=0&&uv.y>=0&&uv.x<255&&uv.y<255))return -1.f;
        int i=int(uv.x),j=int(uv.y);
        float fx=uv.x-i,fy=uv.y-j;
        auto y=[&](int k){
            const float* a=rgb+3*k;
            return .24f*a[0]+.68f*a[1]+.08f*a[2];
        };
        int k=j*256+i;
        return (1-fy)*((1-fx)*y(k)+fx*y(k+1))+fy*((1-fx)*y(k+256)+fx*y(k+257));
    };
    constexpr int cols[]={176,148,152,377,400};
    float shift[5]={},support[5]={};
    for(int j=0;j<5;++j){
        P a=m.p[cols[j]];
        float sum=0,best=0;
        for(int k=-12;k<=12;++k){
            float t=k*.01f;
            P p=a+down*(t*s);
            float gap=simd_dot(p-m.p[17],down)/s;
            if(gap<.085f)continue;
            float up=sample(p-down*(.026f*s)),lo=sample(p+down*(.026f*s));
            float far=sample(p+down*(.048f*s));
            if(up<.12f||lo<0||far<0)continue;
            float drop=up-std::max(lo,far-.025f);
            float score=ramp(.035f,.15f,drop)*ramp(.09f,.29f,drop/up)
                        *ramp(.085f,.145f,gap)*(1-.45f*ramp(.06f,.13f,fabsf(t)));
            best=std::max(best,score);
            float weight=score*score*score;
            shift[j]+=weight*t;sum+=weight;
        }
        if(sum>0)shift[j]/=sum;
        support[j]=best;
    }
    // Require agreement on both sides. Use a soft consensus so a single
    // column entering or leaving the shadow cannot jump the entire mask.
    float total=0,offset=0,left=0,right=0;
    for(int j=0;j<5;++j){
        float votes=0;
        for(int k=0;k<5;++k)
            votes+=support[k]*(1-ramp(.018f,.058f,fabsf(shift[k]-shift[j])));
        float weight=support[j]*ramp(1.5f,3.4f,votes);
        if(j<2)left+=weight;
        if(j>2)right+=weight;
        total+=weight;offset+=weight*shift[j];
    }
    if(total<1)return;
    m.chinTrust=frontal*ramp(1.7f,3.8f,total)*ramp(.1f,.8f,std::min(left,right));
    m.chinEdge=m.p[152]+down*(s*offset/total);
}

// Compare lower-face motion in a coordinate system attached to the eyes
// and nose. Opening the mouth, pitching or turning should allow more motion.
inline void guardJaw(Mesh& m,const Mesh& old,float power){
    if(power<=0 || old.missed || matchCost(m,old)>.36f)return;
    constexpr int pins[]={33,133,362,263,168,6,197,195,5,4};
    P before={},after={};
    for(int i:pins){before+=old.p[i];after+=m.p[i];}
    before/=float(std::size(pins));after/=float(std::size(pins));
    float dot=0,cross=0,energy=0;
    for(int i:pins){
        P a=old.p[i]-before,b=m.p[i]-after;
        dot+=simd_dot(a,b);cross+=simd_dot(spin(a),b);energy+=simd_length_squared(a);
    }
    if(energy<1)return;
    dot/=energy;cross/=energy;
    const float zoom=hypotf(dot,cross),s=span(old)*zoom;
    if(zoom<.84f||zoom>1.18f||s<24.f)return;
    auto predict=[&](int i){
        P a=old.p[i]-before;
        return after+dot*a+cross*spin(a);
    };
    float residual=0;
    for(int i:pins)residual+=simd_distance_squared(predict(i),m.p[i]);
    float trust=1-ramp(.013f,.048f,sqrtf(residual/std::size(pins))/s);
    trust*=1-ramp(.035f,.21f,fabsf(m.yaw-old.yaw)+.45f*fabsf(m.tilt-old.tilt));
    trust*=1-.8f*std::max(m.turn,m.tilt);
    // Do not carry a previous outlier into a well-fitted frame.
    trust*=1.f-ramp(.05f,.70f,chinRisk(old)-chinRisk(m));
    P down=spin(simd_normalize(m.p[263]-m.p[33]));
    auto error=[&](int i){return simd_dot(m.p[i]-predict(i),down)/s;};
    float drift=0;
    for(int i:{152,148,377,176,400})drift+=error(i)*.2f;
    float opening=error(14)-error(13);
    float excess=drift-std::clamp(.83f*opening,-.12f,.12f);
    float trigger=ramp(.012f,.066f,fabsf(excess));
    float weight=trust*std::min(1.f,power*1.60f);
    if(weight<.001f)return;
    const float chin=simd_dot(predict(152)-after,down);
    if(chin<.23f*s)return;
    float common=std::clamp(error(13),std::min(0.f,excess),std::max(0.f,excess));
    for(int i=0;i<478;i++){
        float t=simd_dot(predict(i)-after,down)/chin;
        float jaw=ramp(.60f,.96f,t),lower=ramp(.14f,.72f,t);
        // Remove a coherent stretch across the mesh. Keep local lip shape,
        // including the gap between lips, when both lips drift together.
        float adjust=common*lower*(1-jaw)*trigger + excess*jaw*(.36f+.57f*trigger);
        m.p[i]-=down*(s*weight*adjust);
    }
}
// Carry only the observed lower boundary in face-local coordinates. A hand
// crossing the jaw can erase its shadow for a few frames. Ease in and out
// instead of switching between the measured edge and the mesh in one frame.
inline void stabilizeChin(Mesh& m,const Mesh& old,float power){
    if(power<=0 || old.missed || matchCost(m,old)>.32f)return;
    const float s=span(m),prior=span(old);
    if(std::min(s,prior)<48)return;
    P down=spin(plane(m)),prev=spin(plane(old));
    float strength=std::min(1.f,1.6f*power)*
        (1-ramp(.04f,.22f,fabsf(old.yaw-m.yaw)+.5f*fabsf(old.tilt-m.tilt)));
    if(strength<=0)return;
    float trust=m.chinTrust;
    float memory=(trust<old.chinTrust?.89f:.58f)*strength;
    m.chinTrust+=memory*(old.chinTrust-trust);
    if(old.chinTrust<.01f || m.chinTrust<.01f)return;
    // Follow head rotation and scale, with a small allowance for speaking.
    float oldDepth=simd_dot(old.chinEdge-old.p[2],prev)/prior;
    float opening=simd_dot(m.p[14]-m.p[13],down)/s-simd_dot(old.p[14]-old.p[13],prev)/prior;
    float predicted=oldDepth+.38f*std::clamp(opening,-.055f,.055f);
    float observed=simd_dot(m.chinEdge-m.p[2],down)/s;
    float follow=trust*(1-.48f*strength*old.chinTrust);
    float depth=predicted+(observed-predicted)*follow;
    float base=simd_dot(m.p[152]-m.p[2],down)/s;
    m.chinEdge=m.p[152]+down*(s*std::clamp(depth-base,-.105f,.105f));
}
// Reuse the 256px inference input. A small grid averages pores and reduces
// the effect of a single hot pixel. Never retain a frame or a crop here.
inline void measureCheeks(Mesh& m,Window win,const float* rgb){
    float len=simd_length(win.axis),s=span(m);
    m.cheekTone[0]=m.cheekTone[1]=V{};
    if(len<1||s<48)return;
    P axis=win.axis/len;
    for(int side=0;side<2;side++){
        P center=(m.p[side?280:50]+m.p[side?425:205])*.5f;
        P d=(center+.5f-win.center)*(256.f/len);
        P uv=P{simd_dot(d,axis),simd_dot(d,spin(axis))}+127.5f;
        V sum{};
        for(int j=-3;j<=3;j++)for(int i=-3;i<=3;i++){
            P at=uv+P{float(i),float(j)}*(.014f*s*256.f/len);
            int x=int(roundf(at.x)),y=int(roundf(at.y));
            if(unsigned(x)>=256||unsigned(y)>=256)continue;
            const float *a=rgb+3*(y*256+x);
            float lum=.24f*a[0]+.68f*a[1]+.08f*a[2];
            float hue=(a[0]-a[2])/std::max(.15f,lum);
            float w=ramp(.105f,.27f,lum)*(1-ramp(.79f,.94f,lum))
                   *ramp(-.035f,.085f,hue)*(1-ramp(.68f,1.02f,hue));
            sum+=V{a[0],a[1],a[2],1}*w;
        }
        if(sum.w>1){
            float trust=ramp(1,32,sum.w);
            m.cheekTone[side]=sum/sum.w;
            m.cheekTone[side].w=trust;
        }
    }
}
inline void stabilizeCheeks(Mesh& m,const Mesh& old,float power){
    if(power<=0||m.missed||old.missed)return;
    float poseChange=std::max(fabsf(m.yaw-old.yaw),fabsf(m.tilt-old.tilt));
    float follow=power*(1-ramp(.035f,.16f,poseChange));
    for(int j=0;j<2;++j){
        V &tone=m.cheekTone[j],prior=old.cheekTone[j];
        float distance=simd_length((tone-prior).xyz);
        float k=.93f*follow*std::min(tone.w,prior.w)*(1-ramp(.025f,.13f,distance));
        tone.xyz+=(prior.xyz-tone.xyz)*k;
    }
}
inline void stabilize(Mesh &m,const Mesh& old,float power){
    if(power<=0)return;
    stabilizeCheeks(m,old,power);
    guardJaw(m,old,power);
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
    // Limit extra damping to face contours and cheek guides. Never
    // suppress a real blink, speech or chin movement with this pass.
    static constexpr auto guides=[](){
        std::array<bool,478> g{};
        for(int id:{10,338,297,332,284,251,389,356,454,323,361,288,397,365,
                    136,172,58,132,93,234,127,162,21,54,103,67,109,50,205,280,425})g[id]=true;
        return g;
    }();
    float quiet=1.f-ramp(.016f,.085f,std::max(fabsf(m.yaw-old.yaw),fabsf(m.tilt-old.tilt)));
    quiet*=1-ramp(.012f,.054f,simd_distance(l,r)/s);
    for(int i=0;i<478;i++){
        P p=old.p[i]-l;
        P error=r+p*xx+spin(p)*xy-m.p[i];
        // Higher cutoff for large movements lets blinks and speech through.
        float q=simd_length(error)/(.024f*s);
        float hold=.96f*power/(1+q*q);
        if(guides[i] && quiet>0 && !old.missed)
            hold+=.54f*power*quiet*(1-hold)*(1-ramp(.24f,.88f,q));
        m.p[i]+=error*hold+slide;
    }
    float blend=power*(.96f-.69f*ramp(.025f,.30f,fabsf(m.yaw-old.yaw)));
    m.yaw+=(old.yaw-m.yaw)*blend;
    m.tilt+=(old.tilt-m.tilt)*blend;
    float turn=ramp(.13f,.92f,fabsf(m.yaw));
    float step=.20f+.20f*(1-power);
    m.turn=old.turn+std::clamp(turn-old.turn,-step,step);
    stabilizeChin(m,old,power);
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
