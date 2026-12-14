float tileY(texture2d<half> img,float2 p,float lod,constant Layout& f){
    return Y(float3(img.sample(linearMip,(p+.5f-float2(f.ox,f.oy))/float2(f.rw,f.rh),level(lod)).rgb));
}
// Sample a vertical profile in head coordinates. Fit the rise from dark hair
// into lighter forehead skin. Weak profiles contribute little or no movement.
kernel void hairColumns(constant Layout& f[[buffer(0)]],texture2d<half> img[[texture(0)]],
 texture2d<half,access::write> cols[[texture(1)]],uint2 id[[thread_position_in_grid]]){
    constant P* L=f.landmarks;
    float2 ex=f.across,ey=rot(ex);
    float u=((id.x+.5f)/192.f-.5f)*1.2f;
    float2 start=L[10]+ex*u*f.span;
    float gap=clamp(dot(.5f*(L[105]+L[334])-L[10],ey)/f.span,.12f,.43f);
    float lod=max(0.f,log2(f.span*.018f));
    // Fixed upper anchor in head coordinates. Round it up towards the
    // temples and stay within the front hair rather than moving the crown.
    float base=-.318f+.15f*smoothstep(.14f,.46f,abs(u+.065f*f.yaw))-.028f*f.pitch;
    float sum=.001f,edge=0,skin=0,hair=0;
    for(int i=0;i<42;i++){
        float v=mix(-.245f,gap-.064f,float(i)/41.f);
        float2 p=start+ey*(v*f.span);
        float a=tileY(img,p-ey*(.036f*f.span),lod,f);
        float b=tileY(img,p+ey*(.036f*f.span),lod,f);
        float weight=sq(max(0.f,b-a-.026f))*smoothstep(.18f,.45f,b)
                    *exp(-sq((v+.022f)/.185f))*smoothstep(base,base+.08f,v);
        sum+=weight;edge+=weight*v;skin+=weight*b;hair+=weight*a;
    }
    cols.write(half4(half(base),half(edge/sum),half(smoothstep(.006f,.090f,sum)),half((.74f*skin+.26f*hair)/sum)),id);
}
// Fit the column motion itself. Normalizing an edge by a tiny confidence
// and multiplying the result by a hard key produces visible teeth on the fringe.
kernel void hairFit(constant Layout& f[[buffer(0)]],texture2d<half,access::read> raw[[texture(0)]],
 texture2d<half,access::write> cols[[texture(1)]],uint2 id[[thread_position_in_grid]]){
    float sum=0.f,conf=0.f,base=0.f,edge=0.f,travel=0.f,light=0.f;
    float gap=dot(.5f*(f.landmarks[105]+f.landmarks[334])-f.landmarks[10],rot(f.across))/f.span;
    for(int i=-21;i<=21;i++){
        int j=clamp(int(id.x)+i,0,191);
        float4 h=float4(raw.read(uint2(j,0)));
        float u=(float(j)+.5f)/160.f-.6f+.065f*f.yaw;
        float k=exp(-sq(float(i)/9.2f));
        float b=min(h.y,gap-.062f);
        float room=max(0.f,b-h.x);
        float valid=h.z*smoothstep(.045f,.185f,room);
        float gate=(1.f-smoothstep(.225f,.449f,abs(u)))*smoothstep(.06f,.19f,gap-b);
        float extent=min(.079f,min(.30f*room,max(0.f,(gap-b-.055f)*.50f)));
        sum+=k;conf+=k*valid;base+=k*h.x;edge+=k*valid*b;
        travel+=k*valid*gate*extent;light+=k*valid*h.w;
    }
    float den=conf+.025f*sum;
    cols.write(half4(half(base/sum),half(edge/den),half(travel/sum),half((light+.011f*sum)/den)),id);
}
float2 hairSample(float2 p,constant Layout& f,texture2d<half> img,texture2d<half> cols,
                  float hair,thread float& opacity,thread float& visible){
    float2 x=f.across,y=rot(x);
    float2 uv=local((p-f.landmarks[10])/f.span,x);
    opacity=0;visible=0;
    if(abs(uv.x)>.59f||uv.y<-.36f||uv.y>.45f)return p;
    float4 h=float4(cols.sample(linearMip,float2(.5f+uv.x/1.2f,.5f),level(0)));
    float edge=h.y;
    float travel=min(h.z,.30f*max(0.f,edge-h.x))*(1.f-.23f*f.turn)*(1.f-.25f*f.pitch);
    if(travel<=0.f||uv.y<=h.x)return p;
    float shift=travel*hair*f.a.amount;
    // Monotone inverse curve. The slope stays positive even at maximum travel.
    float amount=smoothstep(h.x,max(h.x+.04f,edge+shift),uv.y);
    float2 source=p-y*(f.span*shift*amount);
    float bound=edge+max(0.f,shift);
    float gap=dot(.5f*(f.landmarks[105]+f.landmarks[334])-f.landmarks[10],y)/f.span;
    float fade=1.f-smoothstep(gap-.080f,gap-.018f,uv.y);
    visible=saturate(travel/.063f)*smoothstep(h.x,max(h.x+.04f,edge),uv.y)
            *(1.f-smoothstep(edge-.03f,edge+.015f,uv.y))*fade;
    if(uv.y>bound+.092f)return p;
    float mask=1.f-smoothstep(bound-.004f,bound+(shift>=0.f?.052f:.092f),uv.y);
    if(shift>=0.f){
        float candidate=tileY(img,source,max(0.f,log2(.012f*f.span)),f);
        float dark=1.f-smoothstep(h.w-.075f,h.w+.16f,candidate);
        mask*=mix(1.f,dark,smoothstep(bound-.040f,bound+.012f,uv.y));
    }
    // Never cut from a fully corrected pixel to a raw pixel at zero motion.
    opacity=mask*fade*smoothstep(0.f,.011f,abs(shift)*amount);
    return source;
}

// Composite only the front hair over the finished 1.4 render. No write
// outside the affected strands. No resampling of the 1.4 face layer.
kernel void fringe(device const float4* source[[buffer(0)]],device float4* dest[[buffer(1)]],
 constant Layout& f[[buffer(2)]],constant float& hair[[buffer(3)]],
 texture2d<half> tile[[texture(0)]],texture2d<half> cols[[texture(1)]],uint2 id[[thread_position_in_grid]]){
    int2 pos=int2(f.ox,f.oy)+int2(id);
    if(f.view==1 && pos.x<int(f.w*f.a.split))return;
    float opacity,visible;
    float2 src=hairSample(float2(pos),f,tile,cols,hair,opacity,visible);
    int di=(f.h-1-pos.y)*f.dstPitch+pos.x;
    if(f.view==10){
        int si=(f.h-1-pos.y)*f.srcPitch+pos.x;
        dest[di]=float4(mix(source[si].rgb,float3(.03,.92,.75),.66f*visible),source[si].a);
        return;
    }
    if(opacity<=0.f)return;
    float4 base=dest[di];
    float3 strand=read4(source,src,f.w,f.h,f.srcPitch).rgb;
    dest[di]=float4(mix(base.rgb,strand,opacity),base.a);
}
