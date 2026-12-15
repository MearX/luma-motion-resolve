// Time each GPU render and compare the first detected frame with a cache hit.
#include "Portrait.mm"
#include <cstdio>
#include <cstring>
#include <cstdlib>
using namespace luma;
int main(int argc,char**argv)try{
    if(argc!=2)return 2;
    @autoreleasepool {
        constexpr int w=3840,h=2160;
        constexpr size_t bytes=w*h*sizeof(V);
        auto dev=MTLCreateSystemDefaultDevice();
        auto q=[dev newCommandQueue];
        auto buffer=[&](){return [dev newBufferWithLength:bytes options:MTLResourceStorageModeShared];};
        auto input=buffer(),out=buffer(),ref=buffer();
        if(!input||!out||!ref||!q)return 3;
        Portrait portrait(argv[1]);
        std::vector<unsigned char> raw(w*h*4);
        auto v=(V*)input.contents,a=(V*)out.contents,b=(V*)ref.contents;
        Options opt;
        if(auto setting=std::getenv("NECK_BLEND")){
            char* end=nullptr;
            long value=std::strtol(setting,&end,10);
            if(end==setting || *end || value<0 || value>100)return 7;
            opt.k.neckBlend=float(value)*.01f;
        }
        bool checked=false;
        int i=0;
        puts("frame,faces,propagated,ms");
        while(true){@autoreleasepool{
            auto n=fread(raw.data(),1,raw.size(),stdin);
            if(!n && feof(stdin))break;
            if(n!=raw.size())return 4;
            for(int j=0;j<w*h;j++){
                auto s=&raw[j*4];
                v[j]=V{float(s[0]),float(s[1]),float(s[2]),255.f}/255.f;
            }
            auto draw=[&](Buf dst){
                return portrait.render((__bridge void*)q,(__bridge void*)input,(__bridge void*)dst,w,h,w,w,i,opt,true);
            };
            auto start=Clock::now();
            auto r=draw(out);
            double ms=elapsed(start);
            if(!checked && r.detected){
                if(!draw(ref).reused || memcmp(a,b,bytes))return 5;
                checked=true;
            }
            printf("%d,%d,%d,%.4f\n",i++,r.detected,r.misses,ms);
        }}
        return i?0:6;
    }
}catch(std::exception& e){fprintf(stderr,"%s\n",e.what());return 1;}
