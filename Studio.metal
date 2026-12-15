float2 rot(float2 v){return float2(-v.y,v.x);}
float Y(float3 c){return dot(c,float3(.24,.68,.08));}
float sq(float v){return v*v;}
float bell(float2 q,float2 scale){float2 z=q/scale;return exp(-dot(z,z));}
float2 local(float2 p,float2 x){return float2(dot(p,x),dot(p,rot(x)));}
float4 read4(device const float4* src,float2 pos,int w,int h,int pitch){
    float2 p=clamp(pos,0.f,float2(w-1,h-1));int2 i=int2(p);
    float2 t=fract(p);int k=(h-1-i.y)*pitch+i.x;
    int b=i.y+1<h?k-pitch:k,dx=int(i.x+1<w);
    return mix(mix(src[k],src[k+dx],t.x),mix(src[b],src[b+dx],t.x),t.y);
}
kernel void scout(device const float4* src[[buffer(0)]],device float *t[[buffer(1)]],constant Sample& s[[buffer(2)]],uint2 id[[thread_position_in_grid]]){
    int r=id.y/128;
    float span=r?min(s.w,s.h)*.76f:max(s.w,s.h);
    if(r>=4)span=min(s.w,s.h)*(r==5?.43f:.61f);
    float2 p=(float2(id.x,id.y%128)+.5f-64.f)*(span/128.f)+float2(s.w-1,s.h-1)*.5f;
    float shift=(r==2?-.28f:r==3?.28f:0.f)*max(s.w,s.h);
    if(s.w>=s.h) p.x+=shift;else p.y+=shift;
    if(r>=4){
        p.y-=.19f*s.h;
        p.x+=(r==6?-.205f:r==7?.205f:0.f)*s.w;
    }
    float3 c=0;
    if(all(p>=0)&&all(p<float2(s.w,s.h))){
        float d=.21f*span/128.f;
        c=(read4(src,p+d,s.w,s.h,s.pitch).rgb+read4(src,p-d,s.w,s.h,s.pitch).rgb+
           read4(src,p+float2(-d,d),s.w,s.h,s.pitch).rgb+read4(src,p+float2(d,-d),s.w,s.h,s.pitch).rgb)*.25f;
    }
    int base=(id.y*128+id.x)*3;
    if(r>=4)c=pow(saturate(c),float3(.76f));
    c=2*saturate(c)-1;t[base]=c.r;t[base+1]=c.g;t[base+2]=c.b;
}
kernel void crop(device const float4* src[[buffer(0)]],device float *t[[buffer(1)]],constant Sample& s[[buffer(2)]],uint2 id[[thread_position_in_grid]]){
    float2 uv=(float2(id)+.5f)/256.f-.5f;
    float2 p=s.center+uv.x*s.axis+uv.y*rot(s.axis)-.5f;
    float3 c=saturate(read4(src,p,s.w,s.h,s.pitch).rgb);
    int base=(id.y*256+id.x)*3;t[base]=c.r;t[base+1]=c.g;t[base+2]=c.b;
}
kernel void tile(device const float4* src[[buffer(0)]],constant Layout& f[[buffer(1)]],
                 texture2d<half,access::write> tex[[texture(0)]],uint2 id[[thread_position_in_grid]]){
    int2 p=int2(id)+int2(f.ox,f.oy);
    tex.write(half4(src[(f.h-1-p.y)*f.srcPitch+p.x]),id);
}
constant int rim[36]={10,338,297,332,284,251,389,356,454,323,361,288,397,365,379,378,400,377,152,148,176,149,150,136,172,58,132,93,234,127,162,21,54,103,67,109};
constant int lids[32]={33,246,161,160,159,158,157,173,133,155,154,153,145,144,163,7,362,398,384,385,386,387,388,466,263,249,390,373,374,380,381,382};
constant int brows[20]={46,53,52,65,55,107,66,105,63,70,276,283,282,295,285,336,296,334,293,300};
constant int lips[20]={61,185,40,39,37,0,267,269,270,409,291,375,321,405,314,17,84,181,91,146};
constant int inner[20]={78,191,80,81,82,13,312,311,310,415,308,324,318,402,317,14,87,178,88,95};
float segment(float2 p,float2 a,float2 b){
    float2 e=b-a;float2 v=p-a;float2 d=v-e*saturate(dot(e,v)/max(.0001f,dot(e,e)));
    return dot(d,d);
}
float sdf(float2 p,constant P *lm,constant int* idx,int n){
    float2 a=lm[idx[n-1]];float d=1e12f;bool inside=false;
    for(int i=0;i<n;i++){
        float2 b=lm[idx[i]];d=min(d,segment(p,a,b));
        float2 e=b-a,v=p-a;
        if((a.y>p.y)!=(b.y>p.y)&&((e.x*v.y>v.x*e.y)==(e.y>0))) inside=!inside;
        a=b;
    }
    return (inside?-1.f:1.f)*sqrt(d);
}
// Head-local cap. Its center and crown share one translation. Transition
// below the fringe is distributed over the forehead, ending above the brows.
float hairWeight(float2 p,constant Layout& f){
    constant P* L=f.landmarks;
    float2 x=f.across,y=rot(x);
    float2 brow=(L[105]+L[334]+L[107]+L[336])*.25f;
    float2 temples=.5f*(L[127]+L[356]);
    float h=clamp(dot(brow-L[10],y)/f.span,.14f,.42f);
    float v=dot(p-L[10],y)/f.span;
    float cx=mix(dot(L[10],x),dot(temples,x),.66f+.29f*f.turn);
    float u=abs((dot(p,x)-cx)/f.span);
    float side=smoothstep(.29f,.55f,u);
    float width=.56f+.043f*f.turn;
    float outside=1.f-smoothstep(width-.17f,width+.11f,u);
    float above=smoothstep(-.73f,-.43f,v-.21f*side+.09f*f.pitch);
    float below=1.f-smoothstep(-.024f+.05f*side,h*(.94f+.30f*side),v);
    return outside*above*below;
}
float2 inverseMap(float2 p,constant Layout& f){
    constant P* L=f.landmarks;constant Knobs& k=f.a;
    float s=f.span;float2 ex=f.across,ey=rot(ex);
    float2 uv=local((p-f.center)/s,ex);
    float2 shift=0;
    // Warp along the local outward normal, not the horizontal screen axis.
    // Occlusion and mouth distance are evaluated separately on each hemiface.
    float2 accum=0;float weights=.37f;
    float2 lipsMid=(L[13]+L[14])*.5f;
    float mouthWidth=clamp(distance(L[61],L[291])/s,.16f,.5f);
    float protectLips=bell(local((p-lipsMid)/s,ex),float2(mouthWidth*.63f,.119f));
    float protectNose=bell(local((p-L[1])/s,ex),float2(.153,.17));
    float expression=saturate(distance(L[13],L[14])/s*6.f);
    for(int i=7;i<=29;i++){
        int j=abs(i-18);float side=i<18?1.f:-1.f;
        float2 a=L[rim[i]],v=(p-a)/s;
        float2 tangent=(L[rim[i+2]]-L[rim[i-2]])/s;
        float2 norm=-rot(tangent)*rsqrt(.0002f+dot(tangent,tangent));
        float facing=dot(norm,ex)*side;
        float farSide=smoothstep(-.26f,.26f,side*f.yaw);
        float room=side>0?f.cheekR:f.cheekL;
        float visible=mix(.2f,1.f,smoothstep(.025f,.33f,room));
        visible*=1.f-.95f*farSide*smoothstep(.13f,.78f,abs(f.yaw));
        visible*=mix(1.f,smoothstep(-.05f,.48f,facing),smoothstep(1.f,4.f,float(j)));
        float radius=mix(.128f,.165f,visible);
        float wt=exp(-dot(v,v)/sq(radius));
        float cheek=exp(-sq((j-9.1f)/2.05f));
        float jaw=exp(-sq((j-6.2f)/2.63f));
        float low=exp(-sq((j-3.5f)/2.45f));
        float2 mid=(L[rim[i-3]]+L[rim[i+3]])*.5f;
        float fair=clamp(dot((a-mid)/s,norm),-.012f,.022f);
        float slim=.041f*k.taper*(jaw+.31f*low+.16f*cheek);
        float drift=slim+.035f*k.zygoma*cheek+.034f*k.mandible*jaw+
            .038f*k.vee*low+.035f*k.width*(cheek+.74f*jaw)+fair*k.curve*.87f;
        float safe=visible*smoothstep(.4f,2.8f,float(j))*(1.f-.32f*expression*low);
        float lift=(.019f*k.mandible*jaw+.009f*k.taper*jaw*f.turn)*safe;
        lift+=(.042f*k.tip-.015f*k.vee)*exp(-sq(j/2.35f))*(1.f-.77f*f.turn);
        float2 normalDir=mix(ex*side,norm,.48f+.43f*f.turn);
        accum+=wt*(safe*normalDir*drift+ey*lift);
        weights+=wt;
    }
    float2 shape=accum/weights*f.angleFactor*(1.f-.96f*protectLips)*(1.f-.95f*protectNose);
    // A soft bound keeps stacked face controls from pinching the jaw.
    shape*=rsqrt(1.f+dot(shape,shape)/sq(.064f));
    float fall=1.f-smoothstep(.50f,.88f,length(uv*float2(1,.82f)));
    float shrink=(1.f-.57f*f.turn)*(1.f-.44f*f.pitch);
    float2 pivot=mix(f.center,(L[168]+L[2])*.5f,.22f+.38f*f.turn);
    shift+=shape+(p-pivot)/s*.065f*k.scale*shrink*fall;
    if(k.hair!=0.f){
        float gap=dot((L[105]+L[334])*.5f-L[10],ey)/s;
        float travel=min(.082f,max(.035f,gap*.31f));
        shift-=ey*(travel*k.hair*(1.f-.23f*f.turn)*(1.f-.29f*f.pitch)*hairWeight(p,f));
    }
    for(int j=0;j<2;j++){
        float2 a=L[j?362:33],b=L[j?263:133];float2 eye=(a+b)*.5f;
        float r=clamp(distance(a,b)/s,.085f,.29f);
        float2 v=(p-eye)/s;float2 q=local(v,ex)/r;float signX=j?1.f:-1.f;
        float z=length(q*float2(1,1.45));
        float visible=(1.f-.98f*smoothstep(.16f,.78f,abs(f.yaw))*smoothstep(-.28f,.28f,signX*f.yaw))
            *smoothstep(.029f,.135f,distance(a,b)/s)*(1.f-.38f*f.pitch);
        shift-=visible*v*(.27f*k.iris*(1.f-smoothstep(.27f,.94f,z)));
        shift+=visible*ey*(.028f*k.eyeTilt*bell(q-float2(.43f*signX,0),float2(.44,.35)));
        float2 bq=local((p-L[j?334:105])/s,ex);
        float sweep=bell(bq,float2(.183,.081));
        shift+=visible*ey*(.038f*k.browY*sweep+.033f*k.browArch*bell(bq-float2(.042f*signX,0),float2(.084,.065)));
    }
    float2 nose=local((p-L[4])/s,ex);
    shift+=f.angleFactor*(1.f-.92f*f.turn)*ex*(k.nose*.23f*nose.x*bell(nose,float2(.146,.117)));
    return p+shift*s*k.amount;
}
// Atlas is expressed in source pixels so filtering radius stays invariant under proxy scaling.
float envelope(float2 p,constant Layout& f){
    float d=-1e8f;
    for(int i=0;i<f.count;i++){
        float2 a=f.hull[i],t=f.hull[(i+1)%f.count]-a;
        d=max(d,dot(p-a,-rot(t))*rsqrt(max(1e-5f,dot(t,t))));
    }
    return d/f.span;
}
kernel void atlas(constant Layout& f[[buffer(0)]],texture2d<half,access::write> map[[texture(0)]],
 texture2d<half,access::write> masks[[texture(1)]],texture2d<half,access::write> zones[[texture(2)]],uint2 id[[thread_position_in_grid]]){
    float2 p=(float2(id)+.5f)/float2(map.get_width(),map.get_height())*float2(f.rw,f.rh)+float2(f.ox,f.oy)-.5f;
    constant P* L=f.landmarks;
    float2 q=f.view>=2?p:inverseMap(p,f);
    float s=f.span;float2 ex=f.across;
    float edge=envelope(q,f);
    float2 face=local((q-f.center)/s,ex);
    float forehead=smoothstep(.25f,.51f,-face.y);
    float jaw=smoothstep(.24f,.53f,face.y);
    float nearCheek=smoothstep(.01f,.24f,-face.x*f.yaw)*(1.f-jaw);
    float margin=.047f+.092f*forehead+.066f*nearCheek+.002f*jaw;
    // Increase softness toward the inside. A wider fade must not push the
    // whitening boundary down the neck, even at maximum intensity.
    float feather=f.a.feather;
    float head=1-smoothstep(-.029f-.078f*feather,margin-.023f*jaw,edge);
    float tone=1-smoothstep(-.065f-.125f*feather,margin+.053f+.057f*forehead-.067f*jaw,edge);
    // Only center the fade on a measured light-to-shadow transition.
    // Cap its outer extent so softness cannot whiten the neck.
    float2 chin=local((q-L[152])/s,ex);
    float fit=f.chinTrust*(1.f-smoothstep(.12f,.39f,abs(chin.x)))*smoothstep(-.23f,-.14f,chin.y);
    head=mix(head,1.f-smoothstep(-.018f-.036f*feather,.027f,edge),fit);
    tone=mix(tone,1.f-smoothstep(-.032f-.062f*feather,.030f,edge),fit);
    float ed=min(sdf(q,L,lids,16),sdf(q,L,lids+16,16))/s;
    float bd=min(sdf(q,L,brows,10),sdf(q,L,brows+10,10))/s;
    float md=sdf(q,L,lips,20)/s;
    // Project the forehead onto the moving brow line. Keep a feathered gap
    // above the brows even when the head pitches down.
    float2 browMid=(L[105]+L[334]+L[107]+L[336])*.25f;
    float2 above=local((q-browMid)/s,ex);
    float tall=clamp(dot(browMid-L[10],rot(ex))/s,.12f,.44f);
    float rise=-above.y+.030f*smoothstep(.08f,.35f,abs(above.x));
    float front=smoothstep(.004f,.073f,rise)*(1.f-smoothstep(.70f,1.22f,rise/tall));
    front*=(1.f-smoothstep(.235f,.405f,abs(above.x)))*smoothstep(.012f,.054f,bd);
    float cheek=0,fold=0,valley=0;
    for(int j=0;j<2;j++){
        float2 eye=L[j?374:145];float side=j?1.f:-1.f;
        float2 v=local((q-eye)/s,ex);
        cheek+=bell(v-float2(.038f*side,.165),float2(.15,.109));
        float2 a=L[j?327:98],b=L[j?291:61];
        // Track the crease from the nasal wing to the moving mouth corner.
        float room=(j?f.cheekR:f.cheekL);
        float lateral=smoothstep(.03f,.4f,room);
        float gate=mix(.91f,1.f,lateral)*(1.f-.78f*smoothstep(.28f,.86f,side*f.yaw));
        float2 axis=ex*side;
        float2 start=a+axis*(s*(.012f+.009f*lateral))-rot(ex)*(.017f*s);
        float2 end=b+axis*(s*(.017f+.016f*lateral))+rot(ex)*(.028f*s);
        float2 arch=mix(start,end,.5f)+axis*(s*(.028f+.037f*lateral));
        float2 last=start;
        float dd=1e9f,broad=1e9f;
        for(int u=1;u<=5;u++){
            float t=u*.2f;
            float2 pt=mix(mix(start,arch,t),mix(arch,end,t),t);
            dd=min(dd,segment(q,last,pt));
            float2 offset=s*(axis*(.030f+.011f*lateral)-rot(ex)*.029f);
            broad=min(broad,segment(q,last+offset,pt+offset));
            last=pt;
        }
        fold+=gate*exp(-dd/sq((.038f+.013f*lateral)*s));
        float2 wing=local((q-a)/s,ex)*float2(side,1);
        float bridge=bell(wing-float2(.074f,-.012f),float2(.107,.102));
        valley+=gate*max(bridge,exp(-broad/sq((.089f+.049f*lateral)*s)));
    }
    float skin=head*smoothstep(-.004f,.041f,ed)*smoothstep(-.005f,.039f,bd)*smoothstep(-.003f,.034f,md);
    // Illumination passes across eyebrow and socket boundaries. Texture work
    // uses the much tighter skin mask above, preserving lashes and eyebrow hair.
    tone*=(.67f+.33f*smoothstep(-.017f,.071f,ed))*(.78f+.22f*smoothstep(-.013f,.066f,bd));
    tone*=(.14f+.86f*smoothstep(-.013f,.036f,md));
    float lip=(1-smoothstep(-.011f,.006f,md))*smoothstep(-.001f,.009f,sdf(q,L,inner,20)/s);
    map.write(half4(half2(q-p),half(skin),half(tone)),id);
    masks.write(half4(half(front),half(cheek),half(fold),half(lip)),id);
    zones.write(half4(half(1-smoothstep(-.006f,.006f,ed)),half(1-smoothstep(-.004f,.008f,bd)),half(saturate(valley)),half(head*smoothstep(-.004f,.037f,md)*smoothstep(.002f,.044f,ed))),id);
}
constexpr sampler linearMip(coord::normalized, address::clamp_to_edge,filter::linear,mip_filter::linear);
float3 blur(texture2d<half> tile,float2 p,float radius){
    float levelNo=max(0.f,log2(radius)-.41f);
    float2 delta=.58f*radius/float2(tile.get_width(),tile.get_height());
    float2 d2=float2(delta.x,-delta.y);
    half3 c=tile.sample(linearMip,p+delta,level(levelNo)).rgb+tile.sample(linearMip,p-delta,level(levelNo)).rgb;
    c+=tile.sample(linearMip,p+d2,level(levelNo)).rgb+tile.sample(linearMip,p-d2,level(levelNo)).rgb;
    return float3(c)*.25f;
}
// Equalize color in a brightness-normalized space. A face-relative
// cheek reference is used only when the sampled patch is plausible skin.
float3 pigment(float3 rgb){return (rgb-Y(rgb))/max(.12f,.22f+Y(rgb));}
// The landmark crop supplies a pose-aware, temporally stabilized cheek sample.
float4 complexion(constant Layout& f,int side){
    constant float* v=f.cheekTone[side];
    float3 c=float3(v[0],v[1],v[2]);
    float room=side?f.cheekR:f.cheekL;
    float w=v[3]*smoothstep(.065f,.26f,room);
    return float4(pigment(c)*w,w);
}

// A band-limited signed change leaves flat light unchanged. Taper both
// polarities equally near strong contours, rather than brightening a zone.
float evenLight(float middle,float nearMean,float broad,float edge){
    float diff=.70f*(nearMean-middle)+.48f*(broad-nearMean);
    float guard=(1.f-smoothstep(.038f,.138f,edge))*
                (1.f-smoothstep(.049f,.135f,abs(broad-middle)));
    return .86f*guard*diff*rsqrt(1.f+sq(diff/.044f));
}
// Reduce the yellow component with a zero-luma vector in the plugin's
// working space. Fall off on neutral, red, clipped and very dark pixels.
float3 reduceYellow(float3 base){
    float y=Y(base);
    float excess=max(0.f,base.g-base.b-.16f*max(0.f,base.r-base.g)-.009f);
    float gate=smoothstep(.008f,.069f,excess)*smoothstep(.11f,.32f,y)*
               (1.f-smoothstep(.73f,.96f,y))*smoothstep(-.042f,.015f,base.r-base.g);
    float3 axis=float3(-.08f,-.09f,1.f);
    return gate*min(.065f,.56f*excess)*(axis-Y(axis));
}
// Hue only. Compare the lower face to the cheeks, keep hair texture and
// stop at strongly saturated colors or genuinely deep beard shadows.
float3 beardTint(float3 base,float4 cheeks){
    float y=Y(base);
    float3 ref=cheeks.rgb/max(.001f,cheeks.w);
    float3 delta=ref-pigment(base);
    float cool=.72f*(delta.r-delta.b)+.28f*(delta.r-delta.g);
    float mask=smoothstep(.013f,.089f,cool)*smoothstep(.12f,.68f,cheeks.w)
        *smoothstep(.105f,.30f,y)*(1.f-smoothstep(.72f,.91f,y))
        *(1.f-smoothstep(.15f,.33f,abs(base.r-base.b)));
    float3 tint=(delta-Y(delta))*(.22f+y);
    return .80f*mask*tint*rsqrt(1.f+dot(tint,tint)/sq(.063f));
}
float beardRegion(float2 point,constant Layout& f){
    constant P* L=f.landmarks;
    float2 mouth=.5f*(L[61]+L[291]);
    float2 uv=local((point-mouth)/f.span,f.across);
    float top=dot(L[2]-mouth,rot(f.across))/f.span;
    float bottom=dot(L[152]-mouth,rot(f.across))/f.span;
    float gate=smoothstep(top+.006f,top+.068f,uv.y)
        *(1.f-smoothstep(bottom-.058f,bottom+.008f,uv.y));
    float width=.20f+.115f*smoothstep(-.04f,.15f,uv.y);
    return gate*(1.f-smoothstep(width-.075f,width+.05f,abs(uv.x)));
}
// A horizontal line is bounded above and below. Reject one-sided transitions
// (fringe, shadows) and vertical edges, following head roll at both scales.
float ridge(texture2d<half> img,float2 p,float2 v,float2 u,float lod,float center){
    float top=Y(float3(img.sample(linearMip,p-v,level(lod)).rgb))-center;
    float bottom=Y(float3(img.sample(linearMip,p+v,level(lod)).rgb))-center;
    float left=Y(float3(img.sample(linearMip,p-u,level(lod)).rgb))-center;
    float right=Y(float3(img.sample(linearMip,p+u,level(lod)).rgb))-center;
    float shoulder=(top+bottom)*.5f;
    float across=(abs(left)+abs(right))*.5f;
    float horizontal=smoothstep(-.004f,.011f,abs(shoulder)-across*.76f);
    float line=max(0.f,abs(shoulder)-.36f*abs(top-bottom));
    return horizontal*line*(shoulder>0.f?1.f:-.46f)*(1.f-smoothstep(.054f,.145f,abs(top-bottom)));
}
// Two wide, oblique lobes interpolate between the nasal wings and the temples.
// Their widths follow the visible cheeks independently while the volume mask
// remains unchanged.
float blushMask(float2 p,constant Layout& f){
    constant P* L=f.landmarks;
    float result=0.f;
    for(int j=0;j<2;j++){
        float side=j?1.f:-1.f;
        float2 wing=L[j?327:98],rimPoint=L[j?454:234];
        float room=j?f.cheekR:f.cheekL;
        float2 center=mix(wing,rimPoint,.54f)-rot(f.across)*(.026f*f.span);
        float2 d=local((p-center)/f.span,f.across)*float2(side,1);
        d.y+=.235f*d.x;
        float width=clamp(room*.69f,.105f,.31f);
        float body=bell(d,float2(width,.168f));
        float fade=smoothstep(.022f,.205f,room)*(1.f-.84f*smoothstep(.21f,.75f,f.yaw*side));
        float nose=smoothstep(-.06f,.10f,d.x+.54f*room);
        result+=fade*body*nose;
    }
    return saturate(result);
}
// Follow the visible jaw on each side, including the transition into the
// beard shadow. The chin alone moves sideways when the subject turns.
float2 neckWeights(float2 p,constant Layout& f,float3 mid,float3 base,float alpha,
                 texture2d<half> img,float2 coord,float2 size,float r,bool blend){
    constant P* L=f.landmarks;
    float2 uv=local((p-L[152])/f.span,f.across);
    float2 cheek=local(((L[234]+L[454])*.5f-L[152])/f.span,f.across);
    float side=abs(uv.x-.90f*cheek.x);
    float gate=(1.f-smoothstep(.30f,.445f,side+.23f*max(0.f,uv.y)))
        *(1.f-smoothstep(.16f,.30f,uv.y))
        *(1.f-smoothstep(.43f,.92f,max(f.turn,f.pitch)));
    // A smooth color transition can reach farther down the neck than
    // spot repair. Taper the sides near the collar and on head rolls.
    float tone=0.f;
    if(blend){
        float width=side+.17f*max(0.f,uv.y)+.11f*abs(f.across.y);
        tone=(1.f-smoothstep(.245f,.390f,width))*(1.f-smoothstep(.215f,.365f,uv.y))
            *(1.f-smoothstep(.36f,.84f,max(f.turn,f.pitch)));
    }
    if(max(tone,gate)<.001f)return 0.f;
    // Lower contour of the convex face hull, measured in face widths.
    float jaw=-1.f;
    for(int i=0;i<f.count;i++){
        float2 a=f.hull[i],t=f.hull[(i+1)%f.count]-a;
        float2 n=-rot(t)*rsqrt(max(1e-5f,dot(t,t)));
        if(dot(n,rot(f.across))>.28f)jaw=max(jaw,dot(p-a,n)/f.span);
    }
    gate*=smoothstep(-.078f,-.008f,jaw)*(1.f-smoothstep(.18f,.32f,jaw));
    tone*=smoothstep(-.072f,-.003f,jaw)*(1.f-smoothstep(.22f,.37f,jaw));
    if(max(tone,gate)<.001f)return 0.f;
    float2 stepUp=rot(f.across)*min(.088f,max(0.f,jaw-.022f))*f.span/size;
    float lod=max(0.f,log2(2.65f*r));
    float3 nearJaw=float3(img.sample(linearMip,coord-stepUp,level(lod)).rgb);
    float3 around=float3(img.sample(linearMip,coord,level(lod)).rgb);
    float hueHere=(around.r-around.g)/max(.048f,around.r-around.b);
    float hueJaw=(nearJaw.r-nearJaw.g)/max(.048f,nearJaw.r-nearJaw.b);
    // A yellow shift below the jaw often indicates a tan/olive collar.
    gate*=1.f-smoothstep(.035f,.13f,hueJaw-hueHere)*smoothstep(.041f,.14f,jaw);
    gate*=smoothstep(.29f,.51f,hueHere);
    float3 c=mix(base,mid,.34f);
    float l=Y(c),rb=(c.r-c.b)/max(.16f,l);
    float rg=(c.r-c.g)/max(.045f,c.r-c.b);
    float color=smoothstep(.046f,.155f,rb)*(1.f-smoothstep(.78f,1.13f,rb))
        *smoothstep(.14f,.38f,rg)*(1.f-smoothstep(.84f,1.18f,rg));
    // Use broad, continuous chroma confidence for grading. The local
    // yellow shift test for individual spots can leave holes in flat skin.
    if(tone>0.f){
        float3 low=mix(around,base,.5f);
        float y=Y(low);
        float rgN=(low.r-low.g)/max(.18f,y);
        float rbN=(low.r-low.b)/max(.18f,y);
        float safe=smoothstep(.022f,.087f,rgN)*smoothstep(.039f,.127f,rbN)
            *(1.f-smoothstep(.81f,1.15f,rbN))*smoothstep(.27f,.49f,hueHere)
            *smoothstep(.09f,.26f,y)*(1.f-smoothstep(.76f,.94f,y));
        float edge=1.f-smoothstep(.034f,.114f,abs(Y(mid)-y));
        float hueFine=(mid.r-mid.g)/max(.045f,mid.r-mid.b);
        safe*=mix(1.f,smoothstep(.235f,.445f,hueFine),smoothstep(.05f,.14f,jaw));
        tone*=safe*edge*smoothstep(.4f,.95f,alpha);
    }
    float repair=gate*color*smoothstep(.075f,.22f,l)*(1.f-smoothstep(.79f,.94f,l))
        *smoothstep(.4f,.95f,alpha)*(1.f-smoothstep(.058f,.154f,abs(Y(base-mid))));
    return float2(repair,tone);
}

// Compare broad chroma only. Carry a fraction of the requested face lift
// across the jaw, leaving the original luminance gradient and grain intact.
float3 blendNeckTone(float3 localColor,float4 ref,float faceMatte,float whitening){
    float y=Y(localColor);
    float confidence=smoothstep(.08f,.45f,ref.w);
    float3 diff=(ref.rgb/max(.001f,ref.w)-pigment(localColor))*(.22f+y);
    float3 chroma=diff*rsqrt(1.f+dot(diff,diff)/sq(.064f));
    float lift=.108f*whitening*saturate(4.f*y*(1.f-y))*smoothstep(.12f,.52f,y);
    return confidence*(1.f-saturate(faceMatte))*(.67f*chroma+.79f*lift*float3(.977f,1.f,1.036f));
}
float3 neckTone(constant Layout& f,float2 point,float3 base,float matte){
    constant P* L=f.landmarks;
    float4 left=complexion(f,0),right=complexion(f,1);
    float u=dot(point-.5f*(L[234]+L[454]),f.across)/f.span;
    float4 ref=mix(left,right,.22f+.56f*smoothstep(-.26f,.26f,u));
    return blendNeckTone(base,ref,matte,f.a.milk);
}

// Symmetric samples cancel a linear lighting gradient. Prefer directions
// running along a shadow edge and ignore pairs crossing clothes or hair.
float4 neckRepair(texture2d<half> img,float2 coord,float2 size,float r,
                  float3 c,float3 fine,float3 mid,float amount){
    float3 sum=0.f;
    float weights=0.f;
    float2 gradient=0.f;
    float variation=0.f,scatter=0.f;
    for(int j=0;j<8;j++){
        float angle=float(j)*.39269908f;
        float2 dir=float2(cos(angle),sin(angle));
        for(int scale=0;scale<2;scale++){
            float2 step=dir*((scale==0?2.30f:4.55f)*r)/size;
            float lod=max(0.f,log2((scale==0?.93f:1.52f)*r));
            float3 a=float3(img.sample(linearMip,coord+step,level(lod)).rgb);
            float3 b=float3(img.sample(linearMip,coord-step,level(lod)).rgb);
            float3 mean=.5f*(a+b);
            float spread=abs(Y(a-b));
            if(scale==0){
                gradient+=dir*Y(a-b);
                variation+=spread;
                scatter+=abs(Y(mean-mid))+.8f*abs((mean.r-mean.g)-(mid.r-mid.g));
            }
            float color=length((a-b)-Y(a-b));
            float wt=1.f/(1.f+sq(spread/.054f)+sq(color/.052f));
            wt*=1.f-smoothstep(.072f,.163f,abs(Y(mean-mid)));
            wt*=1.f-smoothstep(.063f,.147f,length((mean-mid)-Y(mean-mid)));
            sum+=mean*wt;weights+=wt;
        }
    }
    float3 ref=sum/max(.0001f,weights);
    float3 diff=ref-fine;
    float red=diff.g-diff.r;
    float signal=max(abs(Y(diff)),1.55f*max(0.f,red));
    float support=smoothstep(.75f,3.8f,weights);
    // Strong, coherent gradients mark a real jaw boundary or collar. A
    // compact blemish has opposite slopes and lower directional agreement.
    float edge=smoothstep(.031f,.095f,variation*.125f)
        *smoothstep(.52f,.78f,length(gradient)/max(.001f,variation));
    // A raised mark can light up one side and darken the other. At high
    // settings estimate the underlying tone from farther out, where neither
    // slope dominates the samples. Keep the narrow estimate at hard edges.
    float extra=smoothstep(.70f,1.f,amount);
    if(extra>0.f){
        float3 outer=0.f;
        float mass=0.f;
        float lod=max(0.f,log2(2.35f*r));
        for(int j=0;j<8;j++){
            float angle=(float(j)+.5f)*.39269908f;
            float2 step=float2(cos(angle),sin(angle))*(5.8f*r)/size;
            float3 a=float3(img.sample(linearMip,coord+step,level(lod)).rgb);
            float3 b=float3(img.sample(linearMip,coord-step,level(lod)).rgb);
            float3 pair=.5f*(a+b);
            float3 delta=a-b;
            float wt=1.f/(1.f+sq(Y(delta)/.104f)+sq(length(delta-Y(delta))/.046f));
            wt*=1.f-smoothstep(.045f,.11f,abs(Y(pair-ref)));
            wt*=1.f-smoothstep(.032f,.085f,length((pair-ref)-Y(pair-ref)));
            wt*=1.f-smoothstep(.24f,.40f,max(a.r-a.g,b.r-b.g));
            outer+=wt*pair;
            mass+=wt;
        }
        float blend=extra*smoothstep(.4f,2.8f,mass)*(1.f-edge);
        ref=mix(ref,outer/max(.001f,mass),.86f*blend);
        diff=ref-fine;
        red=diff.g-diff.r;
        signal=max(abs(Y(diff)),1.55f*max(0.f,red));
        // Do not treat the small slopes of a spot as a continuous jawline.
        edge*=mix(1.f,smoothstep(.070f,.147f,variation*.125f),extra);
    }
    float threshold=mix(.006f,.0015f,amount)*(1.f-.91f*extra);
    float score=saturate(1.f-threshold/max(threshold,signal))*support*(1.f-.98f*edge);
    // Reconstruct only fine luminance, without carrying the red component
    // or the broad relief of a raised blemish back into the result.
    float micro=Y(c-fine);
    // Nearby symmetrical pairs also identify the low-contrast center of a
    // mark. Suppress texture recovery across its footprint, not just its rim.
    float patch=smoothstep(.008f,.028f,scatter*.125f);
    float clean=(1.f-smoothstep(.008f,.042f,signal))*(1.f-.95f*patch);
    float limit=mix(.0025f,.014f,clean);
    float detail=micro*rsqrt(1.f+sq(micro/limit));
    // Preserve more of the source in quiet, unblemished patches. Keep
    // the pore band out of the repair if it contains broad red variation.
    float band=Y(fine-mid);
    float natural=(1.f-smoothstep(.005f,.024f,abs(band)))
        *(1.f-smoothstep(.004f,.019f,abs(red)));
    float3 correction=ref-c+detail*mix(.20f,1.12f,clean)
        +.42f*band*natural*clean;
    score*=mix(1.f,.24f,sq(clean)*natural);
    return float4(clamp(correction,-.115f,.135f)*score,patch);
}

// Two spatial frequency bands from the source. No generated noise or
// frame-dependent seed. Limit the gain at edges, creases and healing sites.
float skinDetail(float3 high,float3 band,float symmetry,float coarseDiff,
                 float skin,float neck,float repair,float spot,float crease){
    float micro=Y(high),pores=Y(band);
    float textureMask=max(skin,neck);
    float edges=(1.f-smoothstep(.024f,.091f,symmetry))
        *(1.f-smoothstep(.018f,.069f,abs(coarseDiff)));
    float keep=(1.f-smoothstep(.010f,.041f,abs(micro)))
        *(1.f-smoothstep(.012f,.048f,abs(pores)));
    keep*=1.f-smoothstep(.003f,.027f,length(band-pores));
    keep*=1.f-smoothstep(.002f,.022f,repair);
    keep*=1.f-smoothstep(.006f,.024f,band.r-band.g);
    keep*=1.f-saturate(max(spot,crease));
    float detail=1.55f*micro+1.05f*pores;
    detail*=rsqrt(1.f+sq(detail/.024f));
    return detail*textureMask*edges*keep;
}

// Estimate diffuse skin from a soft ring around the highlight. Reject dark
// features and clipped samples. Apply only the low-frequency correction so
// pore texture remains in the source. All radii are relative to face width.
float3 shineCorrection(texture2d<half> img,float2 uv,float2 size,float r,
                       float3 fine,float3 mid,float3 base,float mask){
    float3 center=mix(fine,mid,.73f);
    float y=Y(center);
    if(mask<.001f||y<.34f)return 0.f;
    float lod=max(0.f,log2(2.4f*r));
    float3 sum=0.f;
    float weights=0.f;
    for(int j=0;j<8;j++){
        float2 offset=float2(cos(float(j)*.78539816f),sin(float(j)*.78539816f));
        float3 c=float3(img.sample(linearMip,uv+offset*(7.2f*r)/size,level(lod)).rgb);
        float l=Y(c),warm=(c.r-c.b)/max(.16f,l);
        float w=smoothstep(.09f,.28f,l)*(1.f-smoothstep(.84f,1.01f,l))
            *smoothstep(.012f,.11f,warm)*(1.f-smoothstep(.67f,1.04f,warm))
            *smoothstep(-.025f,.039f,c.r-c.g)*(1.f-smoothstep(.21f,.43f,abs(y-l)));
        sum+=c*w;weights+=w;
    }
    float3 ref=sum/max(.001f,weights);
    float rise=y-Y(ref);
    float pale=(ref.r-ref.b)/max(.15f,Y(ref))-(center.r-center.b)/max(.15f,y);
    float gloss=smoothstep(.018f,.109f,pale);
    float peak=smoothstep(.004f,.053f,y-Y(base));
    float confidence=smoothstep(1.2f,4.6f,weights)*smoothstep(.34f,.69f,y)
        *smoothstep(.018f,.105f,rise)*mix(.16f*peak,1.f,gloss);
    float drop=min(.155f,.79f*max(0.f,rise-.012f));
    float3 tint=clamp((ref-Y(ref))-(center-y),-.047f,.047f);
    return mask*confidence*(-drop+.61f*gloss*tint);
}
// Landmarks locate the nose, not the dark openings. Use the original
// luminance relative to surrounding skin so a misplaced wing landmark
// cannot punch a second pair of holes in the philtrum.
float nostrilGuard(float2 uv,float lum,float fine,float surrounding){
    float region=(1.f-smoothstep(.105f,.168f,abs(uv.x)))*
                 (1.f-smoothstep(.054f,.107f,abs(uv.y+.022f)));
    float y=mix(lum,fine,.4f);
    float drop=surrounding-y;
    return region*smoothstep(.044f,.16f,drop)*smoothstep(.21f,.55f,drop/max(.12f,surrounding));
}
kernel void develop(device const float4* source[[buffer(0)]],device float4* dest[[buffer(1)]],constant Layout& f[[buffer(2)]],
 texture2d<half> tile[[texture(0)]], texture2d<half> field[[texture(1)]],
 texture2d<half> masks[[texture(2)]], texture2d<half> zones[[texture(3)]],uint2 id[[thread_position_in_grid]]){
    int2 pos=int2(f.ox,f.oy)+int2(id);
    int si=(f.h-1-pos.y)*f.srcPitch+pos.x,di=(f.h-1-pos.y)*f.dstPitch+pos.x;
    constant Knobs& a=f.a;
    if(f.view==1 && pos.x<int(f.w*a.split)) return;
    float2 size=float2(f.rw,f.rh),xy=(float2(id)+.5f)/size;
    float4 map=float4(field.sample(linearMip,xy,level(0)));
    float2 delta=map.xy;
    float2 boundary=min(float2(id),size-float2(id)-1);
    delta*=smoothstep(0.f,.042f*f.span,min(boundary.x,boundary.y));
    if(f.view==10){
        float m=hairWeight(float2(pos),f);
        dest[di]=float4(mix(source[si].rgb,float3(.03,.92,.75),.66f*m),source[si].a);
        return;
    }
    bool moved=dot(delta,delta)>.00001f;
    bool neckPreview=f.view==13||f.view==14;
    bool blendEnabled=a.neckBlend>0.f && (f.view<=1||f.view==14||f.view==16);
    bool neckEnabled=((a.neckSpot>0.f || a.textureBoost>0.f) && f.view<=1)||f.view==11||neckPreview||blendEnabled;
    float2 point=float2(pos)+delta;
    bool neckCandidate=neckEnabled && distance(point,f.landmarks[152])<.68f*f.span;
    bool outside=!moved && max(map.w,map.z)<.0001f;
    if(!neckCandidate && (outside||neckPreview)) return;
    float4 pix=moved?read4(source,float2(pos)+delta,f.w,f.h,f.srcPitch):source[si];
    float2 coord=xy+delta/size;
    float3 c=pix.rgb;
    float lum=Y(c);
    float4 regions=float4(masks.sample(linearMip,xy,level(0)));
    float4 features=float4(zones.sample(linearMip,xy,level(0)));
    float r=max(1.4f,f.span*.0102f);
    float3 fine=blur(tile,coord,max(.85f,r*.29f));
    float3 mid=blur(tile,coord,r);
    float3 base=blur(tile,coord,r*3.05f);
    float contrast=abs(Y(mid)-lum);
    // Protect deep shadows, specular highlights, saturated colors, hair and high-contrast edges.
    float l=mix(Y(fine),Y(mid),.46f);
    float warmth=(mid.r-mid.b)/max(.18f,l);
    float skin=map.z*smoothstep(.065f,.245f,l)*(1.f-smoothstep(.88f,1.09f,l))*
        smoothstep(-.22f,.062f,warmth)*(1.f-smoothstep(.68f,1.18f,warmth))*
        (1.f-smoothstep(.115f,.265f,contrast))*smoothstep(.35f,.95f,pix.a);
    float2 weights=neckCandidate ? neckWeights(point,f,mid,base,pix.a,tile,coord,size,r,blendEnabled) : float2(0.f);
    float neck=weights.x;
    if((outside||neckPreview) && max(neck,weights.y)<.0001f)return;
    float coarse=Y(base);
    float2 noseUV=local((point-f.landmarks[2])/f.span,f.across);
    float nostril=nostrilGuard(noseUV,lum,l,coarse);
    skin*=1.f-nostril;
    float allow=1.f;
    float toneWarm=(base.r-base.b)/max(.17f,coarse);
    float tint=smoothstep(-.31f,.052f,toneWarm)*(1.f-smoothstep(.80f,1.46f,toneWarm));
    float matte=map.w*mix(.33f,1.f,tint)*smoothstep(.038f,.255f,coarse)*smoothstep(.022f,.213f,lum)
      *(1.f-smoothstep(.78f,1.08f,lum))*smoothstep(.1f,.94f,pix.a);
    float skinHue=smoothstep(-.12f,.126f,(mid.r-mid.b)/max(.16f,Y(mid)))
       *smoothstep(-.06f,.048f,mid.r-mid.g);
    float outer=1.f-smoothstep(.09f,.72f,map.z);
    matte*=mix(1.f,.09f+.91f*skinHue,outer*(1.f-.8f*max(features.x,features.y)));
    // Suppress whitening on dark fringe edges and the jaw shadow.
    float2 headUV=local((point-f.center)/f.span,f.across);
    float border=max(smoothstep(.30f,.56f,headUV.y),smoothstep(.20f,.45f,-headUV.y));
    matte*=mix(1.f,smoothstep(.085f,.32f,l)*(.24f+.76f*skinHue),border*outer);
    matte*=(1.f-.86f*features.x-.12f*features.y)*(1.f-nostril);
    float hairline=smoothstep(.21f,.39f,-headUV.y);
    float skinLight=smoothstep(.095f,.36f,l)*smoothstep(-.025f,.090f,warmth);
    matte*=mix(1.f,skinLight,hairline);
    skin*=mix(1.f,skinLight,hairline);
    // Dark bangs can cross the forehead below the nominal hairline.
    // Compare locally to the two cheeks rather than using a fixed skin level.
    float2 brow=.25f*(f.landmarks[105]+f.landmarks[334]+f.landmarks[107]+f.landmarks[336]);
    float aboveBrow=dot(brow-point,rot(f.across))/f.span;
    if(aboveBrow>-.038f){
        float2 origin=float2(f.ox,f.oy)-.5f;
        float lod=max(0.f,log2(3.8f*r));
        float ya=Y(float3(tile.sample(linearMip,(f.landmarks[50]-origin)/size,level(lod)).rgb));
        float yb=Y(float3(tile.sample(linearMip,(f.landmarks[280]-origin)/size,level(lod)).rgb));
        float ratio=min(l,lum)/max(.16f,.5f*(ya+yb));
        float strand=(1.f-smoothstep(.32f,.69f,ratio))*smoothstep(-.038f,.028f,aboveBrow);
        allow*=1.f-strand;
    }
    float illumination=features.z;
    // Keep the shadow eligible even when its chroma is deeper than the cheeks.
    float reliefMask=features.w*smoothstep(.044f,.185f,lum)*smoothstep(.22f,.92f,pix.a);
    reliefMask*=(1.f-smoothstep(.09f,.20f,Y(mid)-lum))*(1.f-nostril);
    float front=regions.x;
    if(front>.0001f && (a.forehead>0.f||f.view==6)){
        // Reject strands crossing the forehead by looking along the brow axis.
        float2 stepX=f.across*1.45f*r/size;
        float lod=max(0.f,log2(r*.56f));
        float aY=Y(float3(tile.sample(linearMip,coord+stepX,level(lod)).rgb));
        float bY=Y(float3(tile.sample(linearMip,coord-stepX,level(lod)).rgb));
        float texture=max(abs(aY-bY),abs(.5f*(aY+bY)-Y(fine)));
        front*=(1.f-smoothstep(.028f,.087f,texture))*(1.f-smoothstep(.048f,.128f,abs(coarse-l)));
        front*=smoothstep(.105f,.30f,lum);
    }
    float cheeks=0;
    if(a.flush!=0.f||f.view==7)
        cheeks=blushMask(float2(pos)+delta,f)*skin*smoothstep(.10f,.37f,l)*(1.f-smoothstep(.71f,.96f,l));
    float lipMask=regions.w*smoothstep(.052f,.20f,l)*(1.f-smoothstep(.58f,.86f,l))
                 *smoothstep(.2f,.96f,pix.a)*(1.f-smoothstep(.065f,.175f,abs(lum-l)));
    float occluder=1-smoothstep(.11f,.24f,Y(mid)-lum);
    skin*=occluder;
    neck*=occluder*(1.f-smoothstep(.085f,.19f,contrast));
    float neckCoverage=0.f;
    float3 toneDelta=0.f;
    if(weights.y>.0001f){
        float edge=(1.f-smoothstep(.046f,.135f,contrast))*occluder;
        neckCoverage=weights.y*edge*a.neckBlend;
        toneDelta=neckTone(f,point,base,matte)*(neckCoverage*a.amount);
    }
    if(f.view==14){
        float shown=saturate(9.f*length(toneDelta));
        dest[di]=float4(mix(source[si].rgb,float3(.03,.92,.75),.66f*shown),source[si].a);
        return;
    }
    float3 yellowDelta=0.f,beardDelta=0.f;
    float flatDelta=0.f;
    float cleanSkin=skin*(1.f-smoothstep(.028f,.094f,contrast));
    // Keep the new broad corrections away from eyelids, brows, nostrils
    // and the face perimeter. Do not build a tight feature-specific mask.
    float eyeHeight=abs(dot(point-.5f*(f.landmarks[33]+f.landmarks[263]),rot(f.across))/f.span);
    float broadSkin=cleanSkin*smoothstep(.32f,.89f,map.z)*(.13f+.87f*smoothstep(.065f,.173f,eyeHeight));
    broadSkin*=1.f-.65f*smoothstep(.34f,.49f,abs(headUV.x));
    if(a.deYellow>0.f && (f.view<=1||f.view==16)){
        float coverage=broadSkin+(1.f-broadSkin)*neckCoverage;
        yellowDelta=reduceYellow(base)*(a.amount*a.deYellow*coverage);
    }
    if(a.beard>0.f && cleanSkin>0.f && (f.view<=1||f.view==17)){
        float zone=beardRegion(point,f)*(1.f-smoothstep(.018f,.086f,abs(coarse-l)));
        if(zone>0.f)beardDelta=beardTint(base,complexion(f,0)+complexion(f,1))*
            (zone*cleanSkin*a.amount*a.beard);
    }
    float3 ambient=0.f;
    if(f.view<=1||f.view==15)ambient=blur(tile,coord,r*6.8f);
    if(a.evenness>0.f && cleanSkin>0.f && (f.view<=1||f.view==15)){
        float2 offset=r*2.5f/size;
        float lod=log2(max(1.f,1.6f*r));
        float gx=Y(float3(tile.sample(linearMip,coord+float2(offset.x,0),level(lod)).rgb)
                 -float3(tile.sample(linearMip,coord-float2(offset.x,0),level(lod)).rgb));
        float gy=Y(float3(tile.sample(linearMip,coord+float2(0,offset.y),level(lod)).rgb)
                 -float3(tile.sample(linearMip,coord-float2(0,offset.y),level(lod)).rgb));
        float edge=max(.78f*length(float2(gx,gy)),1.44f*abs(Y(mid)-Y(ambient)));
        edge=max(edge,2.1f*abs(l-coarse));
        float nose=bell(noseUV-float2(0,-.115f),float2(.113f,.180f));
        float guard=(1.f-.86f*nose)*smoothstep(.16f,.40f,l)*(1.f-smoothstep(.71f,.93f,l));
        flatDelta=evenLight(Y(mid),coarse,Y(ambient),edge)*
            (guard*broadSkin*a.evenness*a.amount);
    }
    if(f.view>=15){
        float3 ink=(f.view==15 && flatDelta<0.f)?float3(1,.43,.075):float3(.03,.92,.75);
        float m=f.view==15?abs(flatDelta)*65.f:length(f.view==16?yellowDelta:beardDelta)*34.f;
        dest[di]=float4(mix(c,ink,.73f*saturate(m)*allow),pix.a);
        return;
    }
    float3 neckDelta=0.f;
    float neckPatch=0.f;
    if(neck>.0001f && a.neckSpot>0.f && f.view!=11){
        float4 fix=neckRepair(tile,coord,size,r,c,fine,mid,a.neckSpot);
        neckDelta=fix.rgb*(neck*a.neckSpot*a.amount);
        neckPatch=fix.a*neck*a.neckSpot;
    }
    float3 specular=0.f;
    if((a.shine>0.f && f.view<=1)||f.view==12){
        float protect=1.f-smoothstep(.046f,.134f,contrast);
        float safe=map.z*(1.f-nostril)*protect*smoothstep(.3f,.93f,pix.a)
            *(1.f-smoothstep(.045f,.139f,abs(Y(fine)-coarse)));
        // Focus shine correction on cheeks, forehead and nose.
        float2 eyeMid=.5f*(f.landmarks[33]+f.landmarks[263]);
        float2 eyes=local((point-eyeMid)/f.span,f.across);
        float eyeBand=1.f-smoothstep(.067f,.17f,abs(eyes.y));
        float belowNose=dot(point-f.landmarks[2],rot(f.across))/f.span;
        safe*=(1.f-.91f*eyeBand)*(1.f-.82f*smoothstep(.0f,.14f,belowNose));
        specular=shineCorrection(tile,coord,size,r,fine,mid,base,safe);
    }
    if(f.view>=2){
        float m=f.view==9?regions.z*reliefMask:f.view==8?lipMask:f.view==7?cheeks:f.view==6?skin*front:f.view==4?matte:f.view==5?illumination*reliefMask:skin;
        if(f.view==11)m=max(skin,neck);
        if(f.view==13)m=saturate(16.f*length(neckDelta));
        if(f.view==12)m=saturate(-Y(specular)*11.f);
        m*=allow;
        dest[di]=float4(mix(source[si].rgb,float3(.03,.92,.75),.66f*m),source[si].a);
        return;
    }
    float3 high=c-fine,band=fine-mid;
    float range=.047f+.058f*max(l,.05f);
    float calm=exp(-sq(Y(band)/range));
    float3 out=c-a.velvet*calm*(.89f*band+(1.f-.92f*a.grain)*high);
    float3 diff=base-mid;
    // Isolated dark or red flecks: compare two scales, protect edges that persist at both.
    float redness=(fine.r-fine.g)-(mid.r-mid.g);
    float score=smoothstep(.012f,.058f,max(Y(mid)-Y(fine),1.33f*redness));
    float isolated=1-smoothstep(.034f,.108f,abs(Y(diff)));
    // Veto large edges such as spectacle frames and hard shadow lines.
    float2 probe=1.45f*r/size;
    float detailLevel=max(0.f,log2(r)-.8f);
    float3 x1=float3(tile.sample(linearMip,coord+float2(probe.x,0),level(detailLevel)).rgb);
    float3 x2=float3(tile.sample(linearMip,coord-float2(probe.x,0),level(detailLevel)).rgb);
    float3 y1=float3(tile.sample(linearMip,coord+float2(0,probe.y),level(detailLevel)).rgb);
    float3 y2=float3(tile.sample(linearMip,coord-float2(0,probe.y),level(detailLevel)).rgb);
    float symmetry=max(abs(Y(x1-x2)),abs(Y(y1-y2)));
    isolated*=1-smoothstep(.055f,.16f,symmetry);
    // Let a slightly larger isolated blemish use its surrounding skin.
    // Require support on both axes to avoid erasing long lines or collars.
    float3 ring=.25f*(x1+x2+y1+y2);
    float d=min(Y(.5f*(x1+x2)-fine),Y(.5f*(y1+y2)-fine));
    float red=(fine.r-fine.g)-(ring.r-ring.g);
    float wide=smoothstep(.014f,.074f,max(d,1.16f*red))
        *(1.f-smoothstep(.043f,.11f,abs(Y(base-ring))));
    score=max(score,.88f*wide);
    float3 repair=mix(mid,ring,.52f*wide)+high*.22f;
    float structure=1.f-smoothstep(.034f,.116f,max(0.f,Y(base)-Y(mid)));
    float hairGuard=mix(1.f,structure*smoothstep(.17f,.42f,l),smoothstep(.24f,.42f,-headUV.y));
    float heal=saturate(a.spot*score*isolated*1.47f)*hairGuard;
    out=mix(out,repair,heal);
    // Compare both sides of a dark groove with its low-frequency surround.
    // Transfer luminance at two radii, retaining the original fine texture.
    float broad=Y(ambient);
    float trough=clamp(coarse-Y(fine),0.f,.13f);
    float valleyDepth=clamp(.64f*broad+.36f*coarse-Y(mid),0.f,.17f);
    float shadow=clamp(broad-Y(base),0.f,.086f);
    float brightGuard=1.f-smoothstep(.57f,.88f,l);
    float troughDepth=max(valleyDepth,clamp(.8f*broad+.2f*coarse-Y(fine),0.f,.172f));
    float relief=illumination*a.valley*(.018f+.98f*troughDepth+.42f*shadow);
    float extra=saturate((a.fold-1.f)*2.f);
    float line=regions.z*min(1.f,a.fold)*(trough*.84f+.009f+troughDepth*.52f);
    float correction=(relief+line)*brightGuard;
    correction=correction*rsqrt(1.f+sq(correction/.157f))*reliefMask;
    // A wider, low-frequency lift above 100 avoids reversing the contrast
    // across the fine crease. Sample the adjacent cheek along its normal.
    if(extra>0.f&&regions.z>.001f){
        float side=dot(float2(pos)+delta-f.landmarks[2],f.across)>0.f?1.f:-1.f;
        float2 normal=f.across*side+.33f*rot(f.across);
        float shoulder=Y(blur(tile,coord+normal*(5.4f*r)/size,3.0f*r));
        float localMean=.68f*coarse+.32f*Y(mid);
        float lack=max(0.f,.54f*broad+.46f*shoulder-localMean);
        float fill=.49f*lack+.15f*max(0.f,broad-coarse);
        fill*=rsqrt(1.f+sq(fill/.061f));
        float weight=pow(saturate(regions.z),.68f)*smoothstep(.001f,.042f,regions.z);
        float bonus=extra*weight*fill*brightGuard*reliefMask;
        correction+=bonus*(1.f-.49f*smoothstep(.045f,.143f,correction));
    }
    if(a.unify>0.f && skin>.0001f){
        // Keep the broad lighting gradient. Reduce smaller red/yellow patches
        // and compress uneven local brightness without smoothing fine detail.
        float4 sampleSum=complexion(f,0)+complexion(f,1);
        float3 ref=sampleSum.rgb/max(.01f,sampleSum.w);
        float flat=1.f-smoothstep(.043f,.162f,symmetry);
        float guard=flat*exp(-sq((coarse-l)/.103f));
        float wide=1.f-smoothstep(.042f,.148f,abs(broad-coarse));
        float3 localTone=mix(pigment(base),pigment(ambient),.64f*wide);
        float3 target=mix(localTone,ref,.55f*smoothstep(.07f,1.f,sampleSum.w));
        float3 change=(target-pigment(mix(fine,mid,.32f)))*(.22f+l);
        change*=rsqrt(1.f+dot(change,change)/sq(.084f));
        float shading=.66f*(coarse-l)+.44f*(broad-coarse)*wide;
        shading*=rsqrt(1.f+sq(shading/.049f));
        out+=a.unify*guard*(change*1.17f+shading*(1.f-.76f*illumination));
    }
    if(a.forehead>0.f && front*skin>.0001f){
        float2 across=f.across*r/size,normal=rot(f.across)*r/size;
        float y=Y(fine);
        float small=ridge(tile,coord,.89f*normal,.76f*across,max(0.f,log2(r*.38f)),y);
        float large=ridge(tile,coord,1.92f*normal,1.25f*across,max(0.f,log2(r*.64f)),y);
        float crease=.60f*small+.40f*large;
        float protect=(1.f-smoothstep(.075f,.18f,abs(coarse-y)))*smoothstep(.13f,.32f,l);
        crease*=rsqrt(1.f+sq(crease/.092f));
        out+=a.forehead*front*protect*crease*(1.04f-.52f*a.velvet*calm);
    }
    // Recover two bands of real luminance detail. Suppress long directional
    // edges, red spots and treated creases instead of reintroducing them as pores.
    if(a.grain>0.f && a.velvet>0.f && skin>.0001f){
        float fineY=Y(high),bandY=Y(band);
        float clean=(1.f-smoothstep(.030f,.095f,symmetry))*(1.f-smoothstep(.021f,.067f,abs(bandY)));
        clean*=1.f-smoothstep(.016f,.060f,abs(fineY));
        clean*=1.f-saturate(a.spot*score*1.45f);
        clean*=1.f-saturate(max(front*a.forehead,regions.z*a.fold)*1.15f);
        clean*=1.f-smoothstep(.02f,.105f,correction);
        float restore=.71f*bandY+.51f*fineY;
        restore*=rsqrt(1.f+sq(restore/.020f));
        out+=a.velvet*sq(a.grain)*clean*restore;
    }
    float3 rgb=mix(c,out,saturate(skin*a.amount));
    // Where both controls target the same mark, avoid repairing it twice.
    rgb+=toneDelta+flatDelta+yellowDelta+beardDelta;
    rgb+=neckDelta*(1.f-saturate(skin*heal*a.amount));
    rgb+=specular*(a.shine*a.amount);
    float3 cast=(ambient-Y(ambient))-(mid-Y(mid));
    rgb+=a.amount*(correction*float3(1.01,1,.99)+clamp(cast,-.047f,.047f)*saturate(correction*6.f)*.81f);
    float lift=a.amount*a.milk*matte;
    rgb+=lift*(.108f*saturate(4.f*lum*(1.f-lum))*float3(.977f,1.f,1.036f)+.076f*(l-fine));
    if(a.flush!=0.f){
        // Soft rose with nearly constant luminance, adapted to the lit skin.
        float red=max(0.f,mid.r-mid.g);
        float strength=cheeks*a.amount*a.flush;
        float3 rose=mix(float3(.066,-.021,-.015),float3(.048,-.017,.002),smoothstep(.17f,.54f,warmth));
        float3 reduce=float3(-.52f,.18f,.035f)*red;
        rgb+=abs(strength)*(strength>0.f?rose*(1.f-.57f*smoothstep(.095f,.225f,red)):reduce);
    }
    float eye=features.x*a.glint;
    rgb+=a.amount*eye*((c-fine)*.66f+.14f*lum*(1-lum)+.08f*(c-.34f));
    rgb-=a.amount*features.y*a.browInk*max(0.f,.84f-l)*.21f;
    if(a.lip!=0.f){
        float t=saturate(.5f+.5f*a.lipWarmth);
        float3 pigmentColor=mix(float3(.118f,-.052f,.030f),float3(.134f,-.031f,-.058f),t);
        float saturation=1.f-.57f*smoothstep(.14f,.34f,mid.r-mid.g);
        float3 color=a.lip>0.f?pigmentColor*saturation:-.57f*(mid-Y(mid));
        rgb+=a.amount*lipMask*abs(a.lip)*color;
    }
    if(a.textureBoost>0.f){
        float crease=max(front*a.forehead,regions.z*a.fold);
        float detail=skinDetail(high,band,symmetry,coarse-l,skin,neck,
            length(neckDelta),max(neckPatch,max(heal,score*.75f)),crease);
        rgb+=a.amount*a.textureBoost*detail;
    }
    // Keep the extended range where the user has not requested a change.
    rgb=c+clamp(rgb-c,-max(c,0.f),max(1.f-c,0.f));
    dest[di]=float4(mix(c,rgb,allow),pix.a);
}
kernel void points(device float4* out[[buffer(0)]],constant Layout& f[[buffer(1)]],uint2 id[[thread_position_in_grid]]){
    // One thread per landmark, same color on overlap.
    int2 p=int2(round(f.landmarks[id.x]));
    int r=clamp(int(f.span/240),1,5);
    for(int i=-r;i<=r;++i)for(int j=-r;j<=r;++j){
        int2 t=p+int2(i,j);
        if(i*i+j*j<=r*r&&all(t>=0)&&t.x<f.w&&t.y<f.h){
            int k=(f.h-1-t.y)*f.dstPitch+t.x;
            out[k]=float4(.08,1,.77,1);
        }
    }
}
