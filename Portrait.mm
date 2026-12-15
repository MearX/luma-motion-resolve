#import <Metal/Metal.h>
#import <Foundation/Foundation.h>
#include "Portrait.hpp"
#include "Motion.hpp"
#include <chrono>
#include <deque>
#include <stdexcept>
namespace luma {
using Buf=id<MTLBuffer>;
using Tex=id<MTLTexture>;
using Queue=id<MTLCommandQueue>;
using Cmd=id<MTLCommandBuffer>;
using Clock=std::chrono::steady_clock;
static double elapsed(Clock::time_point start){return std::chrono::duration<double,std::milli>(Clock::now()-start).count();}
static void check(bool valid,const char* error){ if(!valid) throw std::runtime_error(error); }
static void finish(Cmd b,bool sync=true){
    [b commit]; if(!sync) return;[b waitUntilCompleted];
    if(b.status==MTLCommandBufferStatusError) throw std::runtime_error(b.error.localizedDescription.UTF8String);
}
struct GPU {
    id<MTLDevice> dev;
    Queue internal;
    id<MTLLibrary> lib;
    NSMutableDictionary<NSString*,id<MTLComputePipelineState>> *pipes;
    Buf scoutBuf,cropBuf;
    explicit GPU(id<MTLDevice> d,const std::string &folder):dev(d){
        check(d!=nil,"Metal is unavailable"); internal=[dev newCommandQueue];
        NSString* base=[NSString stringWithUTF8String:folder.c_str()];
        NSString* code=@"#include <metal_stdlib>\nusing namespace metal; typedef float2 P;\n";
        NSError *err=nil;
        for(NSString *part in @[@"Shared.h",@"Studio.metal",@"Fringe.metal"]){
            NSString* piece=[NSString stringWithContentsOfFile:[base stringByAppendingPathComponent:part] encoding:NSUTF8StringEncoding error:&err];
            if(!piece) throw std::runtime_error(err.localizedDescription.UTF8String);
            code=[code stringByAppendingString:piece];
        }
        lib=[dev newLibraryWithSource:code options:nil error:&err];
        if(!lib) throw std::runtime_error(err.localizedDescription.UTF8String);
        pipes=[NSMutableDictionary new];
        for(NSString* name in @[@"scout",@"crop",@"tile",@"atlas",@"develop",@"points",@"hairColumns",@"hairFit",@"fringe"]){
            auto pipe=[dev newComputePipelineStateWithFunction:[lib newFunctionWithName:name] error:&err];
            if(!pipe) throw std::runtime_error(err.localizedDescription.UTF8String);
            pipes[name]=pipe;
        }
        scoutBuf=[dev newBufferWithLength:128*128*8*12 options:MTLResourceStorageModeShared];
        cropBuf=[dev newBufferWithLength:256*256*12 options:MTLResourceStorageModeShared];
        check(scoutBuf&&cropBuf,"Model input allocation failed");
    }
    template<typename Block>void kernel(Cmd cb,NSString* name,int w,int h,Block bind) {
        auto e=[cb computeCommandEncoder];
        [e setComputePipelineState:pipes[name]];bind(e);
        [e dispatchThreads:MTLSizeMake(w,h,1) threadsPerThreadgroup:MTLSizeMake(16,16,1)];[e endEncoding];
    }
    Tex texture(int w,int h,bool pyramid=false){
        auto td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float width:w height:h mipmapped:pyramid];
        td.usage=MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite;td.storageMode=MTLStorageModePrivate;
        auto t=[dev newTextureWithDescriptor:td];check(t!=nil,"Metal texture allocation failed");return t;
    }
    float* input(Queue q,Buf src,Sample s,bool isScout){
        Buf b=isScout?scoutBuf:cropBuf; Cmd cb=[q commandBuffer];
        kernel(cb,isScout?@"scout":@"crop",isScout?128:256,isScout?s.passes*128:256,[&](id<MTLComputeCommandEncoder> e){
            [e setBuffer:src offset:0 atIndex:0];[e setBuffer:b offset:0 atIndex:1];[e setBytes:&s length:sizeof(s) atIndex:2];
        });finish(cb);return (float*)b.contents;
    }
};
struct Entry { uint64_t key;double time;int width,height,target,quality;float power;Patch patch;std::vector<Mesh> meshes; };
struct Portrait::State {
    std::string folder;
    std::shared_ptr<Networks> nets;
    std::unique_ptr<GPU> g;
    std::deque<Entry> history;
    std::mutex lock;
    explicit State(std::string f):folder(f){
        static std::mutex guard;static std::weak_ptr<Networks> pool;
        std::lock_guard<std::mutex> l(guard);
        nets=pool.lock();if(!nets){nets=std::make_shared<Networks>(f);pool=nets;}
    }
};
Portrait::Portrait(std::string folder):impl(new State(folder)){}
Portrait::~Portrait()=default;
static uint64_t signature(const float* data,int passes,int w,int h){
    uint64_t hash=((uint64_t)w<<32)^h;
    for(int i=0;i<128*128*3*passes;i+=3){
        uint32_t bits;memcpy(&bits,data+i+(i/3)%3,4);
        hash=(hash^bits)*0x100000001b3ULL;
    }
    return hash;
}
static Layout layout(const Mesh&m,int w,int h,int ip,int op,const Options& opt){
    Layout f{}; f.w=w;f.h=h;f.srcPitch=ip;f.dstPitch=op;f.view=opt.view;f.detail=opt.quality;f.a=opt.k;
    memcpy(f.landmarks,m.p,sizeof(m.p));f.span=span(m);f.across=plane(m);
    for(int j=0;j<2;j++)for(int c=0;c<4;c++)f.cheekTone[j][c]=m.cheekTone[j][c];
    f.center=anchor(m);
    f.turn=m.turn;f.yaw=m.yaw;f.pitch=m.tilt;f.tracking=m.detail;
    f.angleFactor=(1.f-.42f*m.turn)*(1.f-.45f*m.tilt);
    // Projected width between the nasal wing and each outer cheek.
    P axis=f.across;
    f.cheekL=std::clamp(simd_dot(m.p[98]-m.p[234],axis)/f.span,.025f,.95f);
    f.cheekR=std::clamp(simd_dot(m.p[454]-m.p[327],axis)/f.span,.025f,.95f);
    // A projected 3D contour can fold back onto itself beyond a three-quarter view.
    // Take its external envelope so a hidden cheek cannot cut holes in the visible face.
    // Fit only the mask. Keep the mesh used by reshaping, tracking and
    // expression controls untouched. A propagated frame has no fresh edge.
    f.chinTrust=m.missed?0.f:m.chinTrust;
    P down=spin(axis);
    float offset=simd_dot(m.chinEdge-m.p[152],down)/f.span;
    float shift=f.chinTrust*std::clamp(offset,-.11f,.11f)*f.span;
    P rim[44];int n=0;
    for(int k:{10,338,297,332,284,251,389,356,454,323,361,288,397,365,379,378,400,377,152,148,176,149,150,136,172,58,132,93,234,127,162,21,54,103,67,109,1,4,61,291,0,17,33,263}){
        P d=(m.p[k]-m.p[152])/f.span;
        float chin=(1-ramp(.12f,.39f,fabsf(simd_dot(d,axis))))*ramp(-.19f,-.055f,simd_dot(d,down));
        rim[n++]=m.p[k]+down*(shift*chin);
    }
    std::sort(rim,rim+n,[](P a,P b){return a.x==b.x?a.y<b.y:a.x<b.x;});
    auto push=[&](P pt,int first){
        while(f.count>=first+2){
            P a=f.hull[f.count-2],b=f.hull[f.count-1];
            if(simd_dot(spin(b-a),pt-b)>0)break;
            --f.count;
        }
        f.hull[f.count++]=pt;
    };
    for(int i=0;i<n;i++)push(rim[i],0);
    int first=f.count-1;
    for(int i=n-2;i>=0;i--)push(rim[i],first);
    --f.count;
    f.a.amount*=m.gain;
    // A profile template can support a broad contour but cannot reliably tell
    // where eyelashes, lipstick or skin are. Fade those independently.
    float fine=m.detail;
    f.a.iris*=fine;f.a.eyeTilt*=fine;f.a.browY*=fine;f.a.browArch*=fine;
    f.a.nose*=fine;f.a.hair*=fine;f.a.tip*=fine;f.a.curve*=fine;
    float diffuse=.64f+.36f*fine;
    f.a.velvet*=diffuse;f.a.spot*=fine;f.a.unify*=diffuse;f.a.milk*=.88f+.12f*fine;
    f.a.valley*=fine;f.a.flush*=fine;f.a.evenness*=diffuse;f.a.deYellow*=diffuse;f.a.beard*=fine;f.a.fold*=fine;f.a.forehead*=fine;
    f.a.shine*=fine;f.a.neckSpot*=fine;f.a.textureBoost*=fine;f.a.neckBlend*=fine;
    f.a.browInk*=fine;f.a.glint*=fine;f.a.lip*=fine;
    P lo=m.p[0],hi=lo;
    for(auto p:m.p){lo=simd_min(lo,p);hi=simd_max(hi,p);}
    lo-=f.span*.365f;hi+=f.span*.365f;
    // Extend the render area up the rolled head axis only for hair edits.
    if(f.a.hair!=0||f.view==10){
        P crown=f.center-spin(f.across)*(.5f*simd_distance(m.p[10],m.p[152])+.87f*f.span);
        for(float side:{-.78f,.78f}){
            P corner=crown+f.across*(side*f.span);
            lo=simd_min(lo,corner);hi=simd_max(hi,corner);
        }
    }
    f.ox=std::clamp((int)floorf(lo.x),0,w);f.oy=std::clamp((int)floorf(lo.y),0,h);
    f.rw=std::clamp((int)ceilf(hi.x),0,w)-f.ox;f.rh=std::clamp((int)ceilf(hi.y),0,h)-f.oy;
    return f;
}
Result Portrait::render(void* queue,void* src,void* dst,int w,int h,int ip,int op,double time,const Options& cfg,bool sync){
    @autoreleasepool {
        std::lock_guard<std::mutex> l(impl->lock);
        Queue q=(__bridge Queue)queue;
        auto dev=q?q.device:MTLCreateSystemDefaultDevice();
        if(!impl->g||impl->g->dev!=dev) impl->g=std::make_unique<GPU>(dev,impl->folder);
        auto &g=*impl->g;
        Buf a=nil,b=nil;int hostOP=op;
        size_t row=w*sizeof(V);
        check(w>0&&h>0&&src&&dst,"Invalid frame");
        if(q){
            a=(__bridge Buf)src;b=(__bridge Buf)dst;
            if(ip<w||a.length<size_t(ip)*h*16) ip=w;
            if(op<w||b.length<size_t(op)*h*16) op=w;
            check(a.length>=row*h&&b.length>=row*h&&a!=b,"Host Metal buffer layout unavailable");
        }else{
            q=g.internal;
            a=[dev newBufferWithLength:row*h options:MTLResourceStorageModeShared];
            b=[dev newBufferWithLength:row*h options:MTLResourceStorageModeShared];
            check(a&&b&&abs(ip)>=w&&abs(op)>=w,"Invalid staging buffers");
            for(int j=0;j<h;++j)memcpy((V*)a.contents+j*w,(V*)src+j*ip,row);
            ip=op=w;
        }
        // The output must include untouched background pixels. Queue the copy
        // behind the first crop so it overlaps landmark inference on the CPU.
        bool copied=false;
        auto copySource=[&](Cmd cb){
            auto blit=[cb blitCommandEncoder];
            if(ip==w&&op==w)[blit copyFromBuffer:a sourceOffset:0 toBuffer:b destinationOffset:0 size:row*h];
            else for(int j=0;j<h;j++)[blit copyFromBuffer:a sourceOffset:j*ip*16 toBuffer:b destinationOffset:j*op*16 size:row];
            [blit endEncoding];
            copied=true;
        };
        Result result;std::vector<Mesh> meshes;
        if(cfg.k.amount>0||cfg.view>=2){
            auto now=Clock::now();
            Sample s{w,h,ip,cfg.quality==2?8:cfg.quality==1?6:1,{},{}};
            float* preview=g.input(q,a,s,true);
            uint64_t key=signature(preview,s.passes,w,h)^(uint64_t(cfg.target)<<42)^uint64_t(cfg.steady*1000);
            auto &cache=impl->history;
            Patch patch(preview);
            const Entry* prev=nullptr;
            const Entry* adjacent=nullptr;
            const Entry* future=nullptr;
            double distance=3.01;
            for(auto &c:cache){
                if(c.width!=w||c.height!=h||c.target!=cfg.target||c.quality!=cfg.quality||c.power!=cfg.steady)continue;
                if(c.key==key&&(time==c.time||cfg.steady==0)&&(!c.meshes.empty()||cfg.steady==0)){
                    meshes=c.meshes;result.reused=true;break;
                }
                double dt=time-c.time;
                if(cfg.steady<=0||fabs(dt)<.001||fabs(dt)>3.001||patch.cut(c.patch))continue;
                if(!adjacent&&fabs(dt-1)<.001)adjacent=&c;
                if(c.meshes.empty())continue;
                if(dt>0&&dt<distance){prev=&c;distance=dt;}
                if(dt<0&&(!future||fabs(dt)<fabs(future->time-time)))future=&c;
            }
            if(!result.reused){
                if(!prev&&future){prev=future;distance=std::abs(prev->time-time);}
                // A single tracked subject still gets a new 478-point solve every frame.
                // Recheck the full field periodically and on any continuity failure.
                const Mesh *single=nullptr;
                if(cfg.quality==0&&cfg.target==0&&prev&&prev->meshes.size()==1&&
                   fabs(time-prev->time-1.)<.001&&!prev->meshes[0].missed)
                    single=&prev->meshes[0];
                auto search=[&](){
                    if(s.passes==1){
                        s.passes=6;
                        preview=g.input(q,a,s,true);
                    }
                    return impl->nets->find(preview,w,h,std::max(1,cfg.quality));
                };
                std::vector<Window> windows;
                if(!single)windows=search();
                else if(int64_t(floor(time))%12==0){
                    // A low-cost full-frame check catches a larger new subject.
                    windows=impl->nets->find(preview,w,h,0);
                    if(!windows.empty()&&simd_distance(windows.front().center,anchor(*single))>.46f*span(*single))
                        windows=search();
                }
                if(cfg.target==2||cfg.target==3)std::sort(windows.begin(),windows.end(),[&](auto a,auto b){return cfg.target==2?a.center.x<b.center.x:a.center.x>b.center.x;});
                result.scout=elapsed(now);now=Clock::now();
                auto solve=[&](Window win,Mesh &m){
#ifdef LUMA_STRESS
                    if(time==2||time==3)return false;
#endif
                    s.center=win.center;s.axis=win.axis;
                    float *crop=g.input(q,a,s,false);
                    if(!copied){
                        Cmd copy=[q commandBuffer];copySource(copy);finish(copy,false);
                    }
                    if(!impl->nets->solve(crop,win,m))return false;
                    pose(m);measureChin(m,win,crop);measureCheeks(m,win,crop);return true;
                };
                auto verifyChin=[&](Mesh& m){
                    float risk=chinRisk(m);
                    if(risk<.1f)return;
                    Window tight=trackingWindow(m);
                    tight.axis*=.92f;
                    Mesh retry;
                    if(!solve(tight,retry)||retry.confidence<.84f||matchCost(m,retry)>.25f)return;
                    // Only accept an improvement which agrees on eyes and nose.
                    for(int i:{33,263,1})
                        if(simd_distance(m.p[i],retry.p[i])>.043f*span(m))return;
                    if(chinRisk(retry)+.075f<risk)m=retry;
                };
                std::array<bool,3> matched{};
                if(single){
                    const Mesh &last=*single;
                    Window tracked=trackingWindow(last);
                    const float width=span(last);
                    P center=tracked.center;
                    Mesh current;
                    bool same=windows.empty()||simd_distance(windows.front().center,center)<.46f*width;
                    if(same&&solve(tracked,current)&&current.confidence>.80f&&matchCost(current,last)<.30f){
                        verifyChin(current);
                        stabilize(current,last,cfg.steady);
                        matched[0]=true;
                        meshes.push_back(current);
                        windows.clear();
                    }else if(s.passes==1){
                        auto retryStart=Clock::now();
                        windows=search();
                        auto retryDuration=Clock::now()-retryStart;
                        result.scout+=std::chrono::duration<double,std::milli>(retryDuration).count();
                        now+=retryDuration;
                    }
                }
                for(auto &win:windows){
                    Mesh m;
                    if(!solve(win,m)){
                        if(cfg.quality!=2)continue;
                        // Tighten the crop for foreshortened chins and tilted faces.
                        Window retry{win.center+spin(win.axis)*.048f,win.axis*.88f};
                        if(!solve(retry,m))continue;
                    }
                    // Recenter detector boxes the same way as the continuous path.
                    // This also works on seeks and when the host renders out of order.
                    if(m.turn<.45f && m.tilt<.50f){
                        Mesh refined;
                        if(solve(trackingWindow(m),refined) && refined.confidence>.82f &&
                           matchCost(m,refined)<.24f &&
                           simd_distance(m.p[168],refined.p[168])<.09f*span(m))
                            m=refined;
                    }
                    verifyChin(m);
                    int idx=-1;float best=.64f;
                    if(prev)for(size_t j=0;j<prev->meshes.size();++j){
                        if(matched[j])continue;
                        float cost=matchCost(m,prev->meshes[j]);
                        if(cost<best){idx=int(j);best=cost;}
                    }
                    if(idx>=0){
                        matched[idx]=true;
                        stabilize(m,prev->meshes[idx],cfg.steady/float(std::max(1.,distance)));
                    }else if(!prev&&adjacent&&adjacent->meshes.empty()){
                        // Ramp back after a long occlusion, never across an edit.
                        m.gain=1.f-.88f*cfg.steady;
                    }
                    meshes.push_back(m);
                    if(cfg.target!=1||meshes.size()==3)break;
                }
                // A missing detector box does not mean the landmark model has failed.
                if(prev)for(size_t j=0;j<prev->meshes.size();++j){
                    if(meshes.size()>=(cfg.target==1?3:1))break;
                    const Mesh& last=prev->meshes[j];
                    if(matched[j]||last.missed>=64)continue;
                    P step; float cost;
                    bool reliable=patch.track(prev->patch,last,w,h,step,cost);
                    if(!reliable)step={};
                    // Retain a fixed reference, rather than trusting an unbounded
                    // chain of matches. Drop the track if the patch no longer agrees.
                    bool profile=last.turn>.48f||last.tilt>.29f;
                    bool verified=false;
                    if(profile&&last.missed>=1){
                        int baseline=std::min(4,last.missed);
                        for(const auto &ref:cache){
                            if(fabs(ref.time-(time-last.missed-1+baseline))>.001||ref.width!=w||ref.height!=h||
                               ref.quality!=cfg.quality||ref.target!=cfg.target||ref.power!=cfg.steady)continue;
                            for(const Mesh &start:ref.meshes){
                                if(start.missed!=baseline||matchCost(last,start)>.42f)continue;
                                float score;P offset;
                                if(patch.track(ref.patch,start,w,h,offset,score)&&score<16.f){
                                    P target=anchor(start)+offset-anchor(last);
                                    if(simd_distance(step,target)<.11f*span(last)){
                                        step=target*.77f+step*.23f;
                                        verified=true;break;
                                    }
                                }
                            }
                            break;
                        }
                    }
                    P middle=anchor(last)+step;
                    bool nearby=false;
                    for(auto &m:meshes)nearby|=simd_distance(anchor(m),middle)<.62f*span(last);
                    if(nearby)continue;
                    Window seed=trackingWindow(last);
                    seed.center+=step;
                    Mesh m;
                    if((last.missed<6||!verified||last.missed%4==0)&&solve(seed,m)&&matchCost(m,last)<.46f){
                        verifyChin(m);
                        stabilize(m,last,cfg.steady);
                    }else{
                        if(!reliable||cost>(last.missed<2?25.8f:20.f))continue;
                        m=last;
                        for(auto& point:m.p)point+=step;
                        m.missed+=std::max(1,int(std::round(distance)));
                        if(future&&future!=prev&&!future->meshes.empty()){
                            for(auto& other:future->meshes){
                                if(other.missed||matchCost(other,m)>.38f)continue;
                                float fraction=float((time-prev->time)/(future->time-prev->time));
                                for(int k=0;k<478;k++)m.p[k]=last.p[k]+(other.p[k]-last.p[k])*fraction;
                                m.turn=last.turn+(other.turn-last.turn)*fraction;
                                m.yaw=last.yaw+(other.yaw-last.yaw)*fraction;
                                m.tilt=last.tilt+(other.tilt-last.tilt)*fraction;
                                break;
                            }
                        }
                        float age=float(m.missed);
                        float confidence=verified ? (1.f-.27f*ramp(2,8,age))*(1.f-ramp(54,65,age))
                                                   : 1.f-ramp(2,8,age);
                        m.gain=std::clamp(confidence,std::max(0.f,last.gain-.18f),last.gain);
                        if(m.gain<.01f)continue;
                        m.detail=std::min(last.detail,1.f-ramp(2.f,8.f,age));
                    }
                    meshes.push_back(m);
                }
                // On an out-of-order render (or a jump into a missed frame),
                // ask the host for a seed only if current-frame and cache searches failed.
                if(meshes.empty()&&cfg.neighbour&&cfg.steady>0&&cfg.quality>0){
                    for(int off:{-1,1,-2,2}){
                        if(abs(off)>cfg.quality)break;
                        FrameRef input=cfg.neighbour(off);
                        if(!input.pixels)continue;
                        Buf other=nil;Sample probe=s;probe.pitch=input.pitch;
                        if(queue){
                            other=(__bridge Buf)input.pixels;
                            if(probe.pitch<w||other.length<size_t(probe.pitch)*h*16)probe.pitch=w;
                            if(other.length<row*h)continue;
                        }else{
                            if(abs(input.pitch)<w)continue;
                            other=[dev newBufferWithLength:row*h options:MTLResourceStorageModeShared];
                            if(!other)continue;
                            for(int j=0;j<h;++j)memcpy((V*)other.contents+j*w,(V*)input.pixels+j*input.pitch,row);
                            probe.pitch=w;
                        }
                        float* prior=g.input(q,other,probe,true);
                        Patch candidate(prior);
                        if(patch.cut(candidate))continue;
                        auto seeds=impl->nets->find(prior,w,h,cfg.quality);
                        if(cfg.target==2||cfg.target==3)std::sort(seeds.begin(),seeds.end(),[&](auto x,auto y){return cfg.target==2?x.center.x<y.center.x:x.center.x>y.center.x;});
                        for(const auto &win:seeds){
                            Mesh face;
                            probe.center=win.center;probe.axis=win.axis;
                            if(!impl->nets->solve(g.input(q,other,probe,false),win,face))continue;
                            pose(face);
                            P move;float error;
                            if(!patch.track(candidate,face,w,h,move,error)||error>23.5f)continue;
                            for(auto &point:face.p)point+=move;
                            face.missed=abs(off);
                            meshes.push_back(face);
                            if(cfg.target!=1||meshes.size()==3)break;
                        }
                        if(!meshes.empty())break;
                    }
                }
                result.mesh=elapsed(now);
                cache.push_front({key,time,w,h,cfg.target,cfg.quality,cfg.steady,patch,meshes});
                while(cache.size()>(cfg.target==1?128:320))cache.pop_back();
            }
        }
        result.detected=(int)meshes.size();
        Cmd cb=[q commandBuffer];
        if(!copied)copySource(cb);
        for(auto& m:meshes){
            auto f=layout(m,w,h,ip,op,cfg);
            if(f.rw<3||f.rh<3)continue;
            result.center=f.center;result.span=f.span;result.yaw=f.yaw;result.tilt=m.tilt;
            result.gain=m.gain;result.detail=m.detail;result.misses=m.missed;
            // Keep 1.4's exact atlas domain, including the original border when
            // hair is enabled. Isolate the new fringe warp from every face control.
            const bool fringe=(f.view==10 || (f.view<2 && f.a.hair!=0));
            const float hair=f.a.hair;
            f.a.hair=0;
            Buf u=[dev newBufferWithBytes:&f length:sizeof(f) options:MTLResourceStorageModeShared];
            check(u!=nil,"Failed to allocate control buffer");
            if(f.view==3){
                if(m.missed>0)continue;
                g.kernel(cb,@"points",478,1,[&](id<MTLComputeCommandEncoder> e){
                    [e setBuffer:b offset:0 atIndex:0];[e setBuffer:u offset:0 atIndex:1];
                });continue;
            }
            int resolution=cfg.quality==2?576:352;
            float scale=std::min(1.f,float(resolution)/std::max(f.rw,f.rh));
            int aw=std::max(2,int(f.rw*scale)),ah=std::max(2,int(f.rh*scale));
            Tex tile=g.texture(f.rw,f.rh,true),field=g.texture(aw,ah),masks=g.texture(aw,ah),zones=g.texture(aw,ah);
            g.kernel(cb,@"tile",f.rw,f.rh,[&](id<MTLComputeCommandEncoder> e){
                [e setBuffer:a offset:0 atIndex:0];[e setBuffer:u offset:0 atIndex:1];[e setTexture:tile atIndex:0];
            });
            auto mip=[cb blitCommandEncoder];[mip generateMipmapsForTexture:tile];[mip endEncoding];
            if(f.view!=10){
                g.kernel(cb,@"atlas",aw,ah,[&](id<MTLComputeCommandEncoder> e){
                    [e setBuffer:u offset:0 atIndex:0];[e setTexture:field atIndex:0];[e setTexture:masks atIndex:1];[e setTexture:zones atIndex:2];
                });
                g.kernel(cb,@"develop",f.rw,f.rh,[&](id<MTLComputeCommandEncoder> e){
                    [e setBuffer:a offset:0 atIndex:0];[e setBuffer:b offset:0 atIndex:1];[e setBuffer:u offset:0 atIndex:2];
                    [e setTexture:tile atIndex:0];[e setTexture:field atIndex:1];[e setTexture:masks atIndex:2];[e setTexture:zones atIndex:3];
                });
            }
            if(fringe){
                Tex raw=g.texture(192,1),profile=g.texture(192,1);
                g.kernel(cb,@"hairColumns",192,1,[&](id<MTLComputeCommandEncoder> e){
                    [e setBuffer:u offset:0 atIndex:0];[e setTexture:tile atIndex:0];[e setTexture:raw atIndex:1];
                });
                g.kernel(cb,@"hairFit",192,1,[&](id<MTLComputeCommandEncoder> e){
                    [e setBuffer:u offset:0 atIndex:0];[e setTexture:raw atIndex:0];[e setTexture:profile atIndex:1];
                });
                g.kernel(cb,@"fringe",f.rw,f.rh,[&](id<MTLComputeCommandEncoder> e){
                    [e setBuffer:a offset:0 atIndex:0];[e setBuffer:b offset:0 atIndex:1];[e setBuffer:u offset:0 atIndex:2];
                    [e setBytes:&hair length:sizeof(hair) atIndex:3];[e setTexture:tile atIndex:0];[e setTexture:profile atIndex:1];
                });
            }
        }
        finish(cb,sync||!queue);
        if(!queue)for(int j=0;j<h;j++)memcpy((V*)dst+j*hostOP,(V*)b.contents+j*w,row);
        return result;
    }
}
}
