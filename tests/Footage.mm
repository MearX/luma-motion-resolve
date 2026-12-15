// Local single-subject regression probe. Pipe bottom-up 1080p RGBA frames.
// Measure the chin boundary and verify repeat renders use the face cache.
#include "Portrait.mm"
#include <cstdio>
using namespace luma;
int main(int argc,char **argv)try{
    if(argc!=2)return 2;
    @autoreleasepool {
        constexpr int w=1920,h=1080;
        Portrait p(argv[1]);
        Options cfg;
        cfg.view=2;
        bool checked=false;
        std::vector<V> src(w*h),dst(w*h);
        std::vector<unsigned char> bytes(w*h*4);
        puts("frame,faces,propagated,span_px,chin_trust,visible_px");
        int t=0;
        while(true){@autoreleasepool{
            size_t n=fread(bytes.data(),1,bytes.size(),stdin);
            if(!n && feof(stdin))break;
            if(n!=bytes.size())return 3;
            for(int i=0;i<w*h;i++){
                auto a=&bytes[4*i];
                src[i]=V{float(a[0]),float(a[1]),float(a[2]),255.f}/255.f;
            }
            int frame=t++;
            auto render=[&](){return p.render(nullptr,src.data(),dst.data(),w,h,w,w,frame,cfg,true);};
            auto r=render();
            if(!r.detected){printf("%d,0,,,,\n",frame);continue;}
            const Mesh& m=p.impl->history.front().meshes.front();
            P down=spin(plane(m));
            float depth=-1;
            for(int k=-40;k<=40;k++){
                P pt=m.p[152]+down*(k*.005f*r.span);
                int x=lroundf(pt.x),y=lroundf(pt.y);
                if(unsigned(x)>=w||unsigned(y)>=h)continue;
                int i=(h-1-y)*w+x;
                V d=V{.03f,.92f,.75f,1}-src[i];
                if(simd_dot(d,dst[i]-src[i])>.33f*simd_dot(d,d))
                    depth=simd_dot(pt-m.p[2],down);
            }
            printf("%d,%d,%d,%.3f,%.3f,%.3f\n",frame,r.detected,m.missed,r.span,m.chinTrust,depth);
            if(!checked){
                if(!render().reused)return 4;
                checked=true;
            }
        }}
        return t?0:5;
    }
}catch(std::exception& e){fprintf(stderr,"%s\n",e.what());return 1;}
