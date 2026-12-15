#include <ofxsImageEffect.h>
#include "Styles.hpp"
#include <dlfcn.h>
#include <filesystem>
#include <cstdio>
using namespace OFX;
namespace {
using namespace luma;
constexpr char title[]="映颜 Luma Motion 1.4.9";
constexpr char domain[]="studio.lumaportrait.resolve.motion149";
std::string resources(){
    Dl_info info{};
    if(!dladdr((void*)&resources,&info))throw std::runtime_error("Missing OFX binary path");
    return (std::filesystem::path(info.dli_fname).parent_path().parent_path()/"Resources").string();
}
class PortraitFX final : public ImageEffect {
    Clip *in,*out;
    DoubleParam *d[std::size(controls)],*steady;
    ChoiceParam *quality,*view,*target;
    std::unique_ptr<Portrait> engine;
    StyleStore store;
    ChoiceParam *slot;
    StringParam *name,*status;
    PushButtonParam *apply[slotCount];
    int selection() const{
        int n=0;slot->getValue(n);return std::clamp(n,0,slotCount-1);
    }
    void syncNames(){
        for(int n=0;n<slotCount;n++){
            try{
                Style v=store.read(n);
                auto label=v.saved?std::to_string(n+1)+" · "+v.name:defaultName(n);
                apply[n]->setLabels(label,label,label);
            }catch(...){ /* Some hosts keep descriptor labels. The editor still shows the name. */ }
        }
    }
    void showSlot(int n,const Style& v,const std::string& message){
        name->setValue(v.name);
        status->setValue(std::to_string(n+1)+" · "+message);
    }
    void applyStyle(const Style& v,bool clear){
        beginEditBlock(clear?"清除修饰":v.name);
        try{
            for(size_t i=0;i<std::size(controls);++i){
                if(controls[i].section==4)continue;
                double z=100.*(v.k.*controls[i].field);
                if(std::abs(z-std::round(z))<.0001)z=std::round(z);
                d[i]->setValue(z);
            }
            if(!clear)steady->setValue(100.*v.steady);
        }catch(...){endEditBlock();throw;}
        endEditBlock();
    }
public:
    explicit PortraitFX(OfxImageEffectHandle h):ImageEffect(h){
        in=fetchClip(kOfxImageEffectSimpleSourceClipName);out=fetchClip(kOfxImageEffectOutputClipName);
        for(size_t i=0;i<std::size(controls);++i)d[i]=fetchDoubleParam(controls[i].id);
        steady=fetchDoubleParam("steady");quality=fetchChoiceParam("grade");view=fetchChoiceParam("monitor");target=fetchChoiceParam("subject");
        slot=fetchChoiceParam("styleSlot");name=fetchStringParam("styleName");status=fetchStringParam("styleStatus");
        for(int n=0;n<slotCount;n++)apply[n]=fetchPushButtonParam("applyStyle"+std::to_string(n));
        syncNames();
        try{
            int n=selection();
            Style v=store.read(n);
            showSlot(n,v,v.saved?"已保存":"空位");
        }catch(...){ /* A preference error must never disable rendering. */ }
    }
    Options read(double t){
        Options o;
        for(size_t i=0;i<std::size(controls);++i)o.k.*controls[i].field=float(d[i]->getValueAtTime(t)/100.);
        o.steady=steady->getValueAtTime(t)/100.;
        quality->getValueAtTime(t,o.quality);view->getValueAtTime(t,o.view);target->getValueAtTime(t,o.target);
        return o;
    }
    void changedParam(const InstanceChangedArgs& args,const std::string& key) override {
        if(args.reason!=eChangeUserEdit)return;
        for(int n=0;n<3;n++)if(key=="finish"+std::to_string(n)){
            const auto values=portraitFinish(n);
            beginEditBlock(finishNames[n]);
            try{
                for(size_t i=0;i<std::size(controls);++i){
                    const auto& s=controls[i];
                    if(s.section==1)d[i]->setValue(std::round(100.*(values.*s.field)));
                }
                status->setValue(std::string("已应用 ")+finishNames[n]+"，可微调肌肤与光影");
            }catch(...){endEditBlock();throw;}
            endEditBlock();
            return;
        }
        if(key=="clearAdjustments"){
            Style empty;empty.k.amount=1;empty.k.grain=.7;
            empty.k.neckSpot=0;
            empty.k.feather=Options{}.k.feather;
            applyStyle(empty,true);
            status->setValue("已清除修饰，保留已存风格");
            return;
        }
        if(key.rfind("applyStyle",0)!=0&&key!="styleSlot"&&key!="saveStyle"&&key!="renameStyle"&&key!="refreshStyles")return;
        try{
            for(int i=0;i<slotCount;i++)if(key=="applyStyle"+std::to_string(i)){
                Style v=store.read(i);
                slot->setValue(i);
                if(v.saved)applyStyle(v,false);
                showSlot(i,v,v.saved?"已应用 "+v.name:"空位，可保存当前参数");
                syncNames();return;
            }
            const int n=selection();
            if(key=="styleSlot"||key=="refreshStyles"){
                Style v=store.read(n);
                showSlot(n,v,v.saved?"已保存 "+v.name:"空位");syncNames();return;
            }
            std::string label;name->getValue(label);
            if(key=="saveStyle"){
                Options o=read(args.time);
                store.save(n,Style{label,o.k,o.steady,true});
            }else store.rename(n,label);
            auto v=store.read(n);
            showSlot(n,v,(key=="saveStyle"?"已保存 ":"已改名 ")+v.name);
            syncNames();
        }catch(const std::exception& e){
            status->setValue(e.what());
        }
    }
    bool isIdentity(const IsIdentityArguments &a,Clip*& source,double& t) override {
        Options o=read(a.time);
        if(o.view>1)return false;
        bool active=false;
        for(auto &s:controls){
            if(s.section==0||s.section==4||s.field==&Knobs::feather||
               s.field==&Knobs::grain||s.field==&Knobs::lipWarmth)continue;
            if(o.k.*s.field!=0){active=true;break;}
        }
        if(o.k.amount>0&&active)return false;
        source=in;t=a.time;return true;
    }
    void getFramesNeeded(const FramesNeededArguments& a,FramesNeededSetter& outFrames) override {
        int radius=0;
        if(steady->getValueAtTime(a.time)>0)quality->getValueAtTime(a.time,radius);
        outFrames.setFramesNeeded(*in,{a.time-radius,a.time+radius});
    }
    void render(const RenderArguments& a) override {
        std::unique_ptr<OFX::Image> A(in->fetchImage(a.time)),B(out->fetchImage(a.time));
        if(!A||!B)throwSuiteStatusException(kOfxStatFailed);
        const auto u=A->getBounds(),v=B->getBounds();
        if(u.x1!=v.x1||u.x2!=v.x2||u.y1!=v.y1||u.y2!=v.y2||
           A->getPixelComponents()!=ePixelComponentRGBA||B->getPixelComponents()!=ePixelComponentRGBA||
           A->getPixelDepth()!=eBitDepthFloat||B->getPixelDepth()!=eBitDepthFloat)
            throwSuiteStatusException(kOfxStatErrUnsupported);
        Options o=read(a.time);
        std::unique_ptr<OFX::Image> neighbour;
        o.neighbour=[&](int offset)->FrameRef{
            try{
                if(abort())return {};
                neighbour.reset(in->fetchImage(a.time+offset));
                if(!neighbour||neighbour->getPixelDepth()!=eBitDepthFloat||neighbour->getPixelComponents()!=ePixelComponentRGBA)return {};
                auto r=neighbour->getBounds();
                if(r.x1!=u.x1||r.y1!=u.y1||r.x2!=u.x2||r.y2!=u.y2)return {};
                return {neighbour->getPixelData(),neighbour->getRowBytes()/16};
            }catch(...){return {};}
        };
        if(a.isEnabledMetalRender&&!a.pMetalCmdQ)throwSuiteStatusException(kOfxStatFailed);
        try{
            if(!engine) engine=std::make_unique<Portrait>(resources());
            engine->render(a.isEnabledMetalRender?a.pMetalCmdQ:nullptr,A->getPixelData(),B->getPixelData(),
                u.x2-u.x1,u.y2-u.y1,A->getRowBytes()/16,B->getRowBytes()/16,a.time,o);
        }catch(const std::exception& err){
            fprintf(stderr,"[Luma Portrait] %s\n",err.what());throwSuiteStatusException(kOfxStatFailed);
        }
    }
};
class PortraitFactory final:public PluginFactoryHelper<PortraitFactory>{
public:
    PortraitFactory():PluginFactoryHelper<PortraitFactory>(domain,1,4){}
    void describe(ImageEffectDescriptor& desc) override{
        desc.setLabels(title,title,title);desc.setPluginGrouping("Luma Studio");
        desc.setPluginDescription("映颜 Motion · 三档口播质感、面部平整度、肤色去黄、胡青淡化、动态稳定与脸颈肤色衔接。请在显示色彩空间下使用。");
        desc.addSupportedContext(eContextFilter);desc.addSupportedContext(eContextGeneral);
        desc.addSupportedBitDepth(eBitDepthFloat);desc.setRenderThreadSafety(eRenderInstanceSafe);
        desc.setHostFrameThreading(false);desc.setSupportsMultiResolution(false);desc.setSupportsTiles(false);
        desc.setSupportsMultipleClipPARs(false);desc.setTemporalClipAccess(true);desc.setSupportsMetalRender(true);
        desc.setRenderTwiceAlways(false);desc.setSingleInstance(false);
    }
    void describeInContext(ImageEffectDescriptor& desc, ContextEnum) override{
        for(auto name:{kOfxImageEffectSimpleSourceClipName,kOfxImageEffectOutputClipName}){
            auto port=desc.defineClip(name);port->addSupportedComponent(ePixelComponentRGBA);port->setSupportsTiles(false);
            if(std::string(name)==kOfxImageEffectSimpleSourceClipName)port->setTemporalClipAccess(true);
        }
        auto page=desc.definePageParam("Controls");
        auto add=[&](auto p,const char* text,GroupParamDescriptor* g=nullptr){
            p->setLabels(text,text,text);if(g)p->setParent(*g);page->addChild(*p);
        };
        auto choose=[&](const char* name,const char* label,int value,std::initializer_list<const char*> items){
            auto c=desc.defineChoiceParam(name);for(auto s:items)c->appendOption(s);c->setDefault(value);add(c,label);
        };
        auto dial=[&](const char* name,const char* label,int min,int value,GroupParamDescriptor *parent,const char* hint,int max=100){
            auto p=desc.defineDoubleParam(name);
            p->setDoubleType(eDoubleTypePlain);p->setRange(min,max);p->setDisplayRange(min,max);
            p->setIncrement(1);p->setDefault(value);p->setDigits(0);if(*hint)p->setHint(hint);add(p,label,parent);
        };
        dial("mix","总强度",0,100,nullptr,"同步控制脸型、五官、修肤效果。");
        choose("monitor","查看",0,{"成片","左原右修","修肤范围","478 点定位","美白范围","鼻翼填光范围","抬头纹范围","颊色范围","唇色范围","法令纹范围","头发移动范围","祛痘范围（含颈部）","油光识别","颈部祛痘实际修复","脸颈肤色衔接范围","面部平整度（青提橙压）","肤色去黄范围","胡青淡化范围"});
        choose("subject","处理对象",0,{"最大人脸","多人（最多三人）","画面最左","画面最右"});
        choose("grade","处理质量",Options{}.quality,{"实时优先 · 单人跟踪","均衡 · 邻帧补位","精细 · 前后两帧"});
        auto presets=desc.defineGroupParam("styles");presets->setOpen(true);add(presets,"一键风格");
        auto button=[&](std::string id,std::string label,const char* hint,GroupParamDescriptor* group){
            auto btn=desc.definePushButtonParam(id);btn->setHint(hint);add(btn,label.c_str(),group);
        };
        for(int n=0;n<3;n++)
            button("finish"+std::to_string(n),finishNames[n],"重设肌肤与光影，保留总强度、脸型、五官、动态稳定和自存风格。",presets);
        for(int n=0;n<slotCount;n++)
            button("applyStyle"+std::to_string(n),defaultName(n),"点击应用已存风格。空位只选中保存位置，保留当前参数。",presets);
        button("clearAdjustments","清除修饰","清除本片段的修饰，已保存的风格不受影响。",presets);
        auto editor=desc.defineGroupParam("styleEditor");editor->setOpen(true);add(editor,"保存与改名",presets);
        auto transient=[](ValueParamDescriptor *p){
            p->setAnimates(false);p->setIsPersistant(false);p->setEvaluateOnChange(false);p->setCanUndo(false);
        };
        auto slot=desc.defineChoiceParam("styleSlot");transient(slot);
        for(int n=0;n<slotCount;n++)slot->appendOption("位置 "+std::to_string(n+1));
        slot->setDefault(0);slot->setHint("只选择保存位置，不会改动画面的当前参数。");add(slot,"保存位置",editor);
        auto name=desc.defineStringParam("styleName");transient(name);name->setStringType(eStringTypeSingleLine);
        name->setDefault(defaultName(0));add(name,"风格名称",editor);
        button("saveStyle","保存到所选位置","用当前帧的修饰、总强度和动态稳定覆盖所选位置。",editor);
        button("renameStyle","仅修改名称","保留已存参数，只修改风格名称。",editor);
        button("refreshStyles","刷新风格","读取其他片段最新保存的名称。",editor);
        auto state=desc.defineStringParam("styleStatus");transient(state);state->setStringType(eStringTypeLabel);
        state->setDefault("选择位置后可保存风格");add(state,"状态",editor);
        const char* labels[]={"","肌肤与光影","脸型轮廓","眉眼与五官","动态与对比"};
        Options initial;
        for(int n=1;n<=4;n++){
            auto group=desc.defineGroupParam("panel"+std::to_string(n));group->setOpen(n==1);add(group,labels[n]);
            for(auto s:controls)if(s.section==n)dial(s.id,s.name,s.min,std::round(100*(initial.k.*s.field)),group,s.hint,s.max);
            if(n==4)dial("steady","动态稳定",0,62,group,"稳定面部轮廓和两颊参考肤色，转头或光照变化时减弱平滑。设为 0 关闭跨帧跟踪，保留单帧侧脸保护。");
        }
    }
    ImageEffect *createInstance(OfxImageEffectHandle h,ContextEnum) override {return new PortraitFX(h);}
};
}
void OFX::Plugin::getPluginIDs(PluginFactoryArray& a){static PortraitFactory factory;a.push_back(&factory);}
