#include "Mesh.hpp"
#include <onnxruntime_cxx_api.h>
namespace luma {
namespace {
struct Graph {
    Ort::Session session;
    std::string input;
    std::vector<std::string> names;
    std::vector<const char*> outputs;
    std::vector<int64_t> shape;
    Graph(Ort::Env& env,const std::string &file,Ort::SessionOptions &opt):session(env,file.c_str(),opt) {
        Ort::AllocatorWithDefaultOptions alloc;
        input=session.GetInputNameAllocated(0,alloc).get();
        shape=session.GetInputTypeInfo(0).GetTensorTypeAndShapeInfo().GetShape();
        if(!shape.empty()&&shape[0]<0)shape[0]=1;
        for(size_t i=0;i<session.GetOutputCount();i++) names.emplace_back(session.GetOutputNameAllocated(i,alloc).get());
        for(auto &n:names) outputs.push_back(n.c_str());
    }
    auto run(float *rgb,int size) {
        if(shape!=std::vector<int64_t>{1,size,size,3}) throw std::runtime_error("Unexpected network dimensions");
        auto cpu=Ort::MemoryInfo::CreateCpu(OrtArenaAllocator,OrtMemTypeDefault);
        auto x=Ort::Value::CreateTensor<float>(cpu,rgb,3*size*size,shape.data(),4);
        const char *n=input.c_str();
        return session.Run(Ort::RunOptions{nullptr},&n,&x,1,outputs.data(),outputs.size());
    }
};
struct Candidate { P c, eyes; float size, score; };
}
struct Networks::Impl {
    Ort::Env env{ORT_LOGGING_LEVEL_ERROR,"LumaPortrait"};
    Ort::SessionOptions opts;
    Graph box, surface;
    Ort::SessionOptions& config(){ opts.AddConfigEntry("session.intra_op.allow_spinning","0");opts.SetIntraOpNumThreads(2).SetInterOpNumThreads(1).SetGraphOptimizationLevel(ORT_ENABLE_ALL);return opts; }
    Impl(std::string path):box(env,path+"/face_detector.onnx",config()),
        surface(env,path+"/face_landmarks_detector.onnx",opts){}
};
Networks::Networks(std::string path):model(new Impl(path)){}
Networks::~Networks()=default;
std::vector<Window> Networks::find(float *rgb,int w,int h,int mode){
    std::vector<Candidate> list,reserve;
    for(int pass=0;pass<(mode==2?8:mode==1?6:1);++pass){
        if(mode==1&&pass>=2&&pass<4)continue;
        if(pass>4&&!list.empty())break;
        float span=pass?std::min(w,h)*.76f:std::max(w,h);
        if(pass>=4)span=std::min(w,h)*(pass==5?.43f:.61f);
        P offset=pass>=4?P{(pass==6?-.205f:pass==7?.205f:0.f)*w,-.19f*h}:P{};
        float shift=(pass==2?-.28f:pass==3?.28f:0.f)*std::max(w,h);
        auto y=model->box.run(rgb+pass*128*128*3,128);
        const float *loc=nullptr,*logit=nullptr;
        for(auto &z:y) {
            size_t count=z.GetTensorTypeAndShapeInfo().GetElementCount();
            if(count==896*16) loc=z.GetTensorData<float>();
            if(count==896) logit=z.GetTensorData<float>();
        }
        if(!loc||!logit) throw std::runtime_error("Invalid face detector");
        for(int i=0;i<896;i++){
            if(logit[i]<-1.02f) continue;
            int stride=i<512?8:16, cell=i<512?i/2:(i-512)/6, row=128/stride;
            const float *v=loc+16*i;
            P s={(cell%row+.5f)*stride+v[0],(cell/row+.5f)*stride+v[1]};
            P center=offset+(s-64.f)*(span/128.f)+P{w*.5f+(w>=h?shift:0),h*.5f+(w<h?shift:0)};
            float size=span*std::abs(v[2]+v[3])/256.f;
            if(size<19||center.x<0||center.x>=w||center.y<0||center.y>=h) continue;
            P eyes={v[6]-v[4],v[7]-v[5]};
            if(simd_length(eyes)<.1f) continue;
            Candidate hit{center,simd_normalize(eyes),size,1.f/(1.f+expf(-logit[i]))};
            if(logit[i]>=.055f)list.push_back(hit);
            else if(mode>0)reserve.push_back(hit);
        }
    }
    // Revisit borderline boxes only if no strong box was found. Require
    // consensus between detector anchors and verify using the landmark model.
    if(list.empty()&&!reserve.empty()){
        auto best=*std::max_element(reserve.begin(),reserve.end(),[](auto a,auto b){return a.score<b.score;});
        for(auto &c:reserve)if(simd_distance(c.c,best.c)<.30f*best.size&&simd_dot(c.eyes,best.eyes)>.8f)list.push_back(c);
        if(list.size()<2||best.score<.34f)list.clear();
    }
    std::sort(list.begin(),list.end(),[](auto a,auto b){return a.score>b.score;});
    std::vector<Window> out;
    for(auto &a:list){
        if(a.score<.34f) continue;
        float weight=0,size=0; P center={},axis={};
        for(auto &b:list) if(b.score>0&&simd_distance(a.c,b.c)<.45f*(a.size+b.size)){
            float k=b.score*b.score;
            weight+=k;size+=k*b.size;center+=b.c*k;axis+=b.eyes*k;b.score=0;
        }
        if(weight<=0||simd_length(axis)<.01f) continue;
        size/=weight;axis=simd_normalize(axis);
        out.push_back({center/weight-spin(axis)*(.042f*size),axis*(size*1.56f)});
        if(out.size()==6) break;
    }
    std::sort(out.begin(),out.end(),[](auto a,auto b){return simd_length(a.axis)>simd_length(b.axis);});
    return out;
}
bool Networks::solve(float *rgb,Window win,Mesh &m){
    auto y=model->surface.run(rgb,256);
    const float* xyz=nullptr;
    float presence=-100;
    for(auto &z:y){
        auto info=z.GetTensorTypeAndShapeInfo();
        if(info.GetElementCount()==1434) xyz=z.GetTensorData<float>();
        if(info.GetElementCount()==1&&info.GetShape().size()==4) presence=*z.GetTensorData<float>();
    }
    if(!xyz) throw std::runtime_error("Invalid mesh");
    m.confidence=1.f/(1.f+expf(-presence));
    if(!(m.confidence>.64f)) return false;
    for(int i=0;i<478;i++){
        P uv={xyz[i*3],xyz[i*3+1]};
        if(!std::isfinite(uv.x+uv.y)||simd_length(uv-128.f)>288.f) return false;
        uv=uv/256.f-.5f;
        m.depth[i]=xyz[i*3+2]*(simd_length(win.axis)/256.f);
        if(!std::isfinite(m.depth[i])||fabsf(m.depth[i])>simd_length(win.axis))return false;
        m.p[i]=win.center+win.axis*uv.x+spin(win.axis)*uv.y;
    }
    return simd_distance(m.p[33],m.p[263])>10 && simd_distance(m.p[10],m.p[152])>23;
}
}
