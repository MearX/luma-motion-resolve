#pragma once
#include "Portrait.hpp"
namespace luma {
struct Slider { const char *id,*name;float Knobs::*field; int section;int min=0; const char*hint="";int max=100; };
constexpr Slider controls[]={
 {"mix","总强度",&Knobs::amount,0,0,"设为零可检查原片。"},
 {"velvet","磨皮",&Knobs::velvet,1},
 {"grain","纹理保留",&Knobs::grain,1,0,"磨皮时回补原片的细小肤纹，抑制斑点和已淡化的纹路。"},
 {"textureBoost","皮肤纹理增强",&Knobs::textureBoost,1,0,"独立增强脸部和颈部原有的细微明暗纹理。无需开启磨皮。先试 20–40，噪点多时适当降低。"},
 {"spot","祛痘淡斑",&Knobs::spot,1,0,"减弱孤立小暗点和泛红，保留周围肤纹。"},
 {"neckHeal","颈部祛痘",&Knobs::neckSpot,1,0,"独立修复下颌和颈部的暗点、泛红和凸起。70 以上加强残留痘印处理，保留细纹。"},
 {"shine","去油光",&Knobs::shine,1,0,"柔和压低皮肤上局部偏白的反光，保留纹理和大范围光影。可在查看中检查油光识别。"},
 {"feather","边缘羽化",&Knobs::feather,1,0,"控制修肤、美白在脸部轮廓内侧的过渡宽度。50 为推荐值，0 仍保留基础柔边。"},
 {"unify","匀肤",&Knobs::unify,1,0,"减轻局部泛红、偏黄和斑驳明暗，保留两侧受光差异。"},
 {"milk","美白",&Knobs::milk,1},
 {"neckBlend","脸颈肤色衔接",&Knobs::neckBlend,1,0,"根据两颊肤色协调颈部色调，随美白轻微提亮，保留下颌投影。先试 35–55，可在查看中检查实际调整范围。"},
 {"flush","颊色",&Knobs::flush,1,-100,"向右增加自然红润，向左减淡泛红。范围沿苹果肌延伸到外侧脸颊。"},
 {"evenness","面部平整度",&Knobs::evenness,1,0,"减弱局部明暗起伏，保留大范围光影和细纹。需要额外提亮时用下方填光。"},
 {"deYellow","肤色去黄",&Knobs::deYellow,1,0,"柔和降低皮肤的偏黄程度，避免整体提亮。随脸颈肤色衔接延伸到颈部。"},
 {"beardFade","胡青淡化（试用）",&Knobs::beard,1,0,"参考双颊颜色，减少口周及下巴的灰青色。保留胡茬，不去除胡须。先试 15–30。"},
 {"valley","鼻基底与苹果肌填光",&Knobs::valley,1,0,"抬起鼻翼外侧到嘴角的凹陷阴影，保留苹果肌的亮面。"},
 {"fold","淡化法令纹",&Knobs::fold,1,0,"100 以内沿用原有强度。超过 100 加强鼻翼到嘴角的深纹提亮。",150},
 {"forehead","淡化抬头纹",&Knobs::forehead,1,0,"沿眉毛上方的横向纹路柔化明暗，保留额头大范围光影。"},
 {"taper","瘦脸",&Knobs::taper,2},
 {"scaleFace","小脸",&Knobs::scale,2},
 {"widthFace","窄脸",&Knobs::width,2,-100},
 {"curve","流畅脸",&Knobs::curve,2},
 {"mandible","下颌线",&Knobs::mandible,2,-100,"收紧下颌角并轻提轮廓。"},
 {"zygoma","收颧骨",&Knobs::zygoma,2,-100},
 {"vee","V 脸",&Knobs::vee,2},
 {"chinLength","下巴长度",&Knobs::tip,2,-100,"向右缩短，向左拉长。"},
 {"fringe","发际线",&Knobs::hair,2,-100,"向右拉长额前头发，向左缩短。保留头顶轮廓，依据发根与皮肤的明暗差估计范围。"},
 {"iris","大眼",&Knobs::iris,3},
 {"glint","清透眼神",&Knobs::glint,3},
 {"eyeTilt","眼尾上扬",&Knobs::eyeTilt,3,-100},
 {"browY","眉毛高度",&Knobs::browY,3,-100},
 {"browArch","眉峰弧度",&Knobs::browArch,3,-100},
 {"browInk","眉色深浅",&Knobs::browInk,3,-100},
 {"noseRefine","鼻翼收窄",&Knobs::nose,3,-100},
 {"lipTone","唇色浓度",&Knobs::lip,3,-100,"向右增加唇部血色，向左淡化。保护牙齿、唇纹和高光。"},
 {"lipWarmth","唇色冷暖",&Knobs::lipWarmth,3,-100,"向左偏玫瑰，向右偏珊瑚。搭配正值唇色浓度使用。"},
 {"wipe","分屏位置",&Knobs::split,4}
};

inline constexpr const char* finishNames[]={"纪录片自然","商业精修","通透美颜"};
constexpr int slotCount=4;
inline std::string defaultName(int index){return "我的风格 "+std::to_string(index+1);}
struct Style {std::string name; Knobs k{}; float steady=.62f; bool saved=false;};
// Names are display strings only. Slot IDs determine the file names.
class StyleStore {
    std::string folder;
public:
    explicit StyleStore(std::string root={});
    Style read(int index)const;
    void save(int index,const Style& value)const;
    void rename(int index,const std::string& name)const;
};
}
