// Metal unit test for the production shader. No project or portrait is needed.
#import <Metal/Metal.h>
#import <Foundation/Foundation.h>
#include "../Portrait.hpp"
#include <cassert>
#include <cstdio>
#include <cmath>
#include <initializer_list>

int main(){
    @autoreleasepool {
        id<MTLDevice> dev=MTLCreateSystemDefaultDevice();
        if(!dev){fprintf(stderr,"Metal is unavailable\n");return 1;}
        NSMutableString* src=[NSMutableString stringWithString:@"#include <metal_stdlib>\nusing namespace metal; typedef float2 P;\n"];
        NSError *err=nil;
        for(NSString* path in @[@"Shared.h",@"Studio.metal",@"Fringe.metal"]){
            NSString* code=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:&err];
            if(!code){NSLog(@"%@",err);return 2;}
            [src appendString:code];
        }
        [src appendString:@R"metal(
kernel void probeDetail(device float* values[[buffer(0)]],constant Layout& f[[buffer(1)]],uint i[[thread_position_in_grid]]){
    float3 high=float3(.004f);
    float3 band=float3(.006f);
    if(i==0)values[i]=skinDetail(high,band,0,0,1,0,0,0,0);
    if(i==1)values[i]=skinDetail(high,band,0,0,0,1,0,0,0);
    if(i==2)values[i]=skinDetail(high,band,0,0,0,0,0,0,0);
    if(i==3)values[i]=skinDetail(high,band,0,0,1,0,.08f,0,0);
    if(i==4)values[i]=skinDetail(high,band,.22f,0,1,0,0,0,0);
    if(i==5)values[i]=skinDetail(-high,-band,0,0,1,0,0,0,0);
    if(i==6)values[i]=skinDetail(0.f,0.f,0,0,1,1,0,0,0);
    if(i==7)values[i]=skinDetail(high,band,0,0,1,0,0,1,0);
    if(i==8)values[i]=nostrilGuard(float2(.06,-.03),.04,.09,.42);
    if(i==9)values[i]=nostrilGuard(float2(.06,.026),.62,.62,.64);
    if(i==10)values[i]=nostrilGuard(float2(.25,-.03),.04,.09,.42);
    if(i==11)values[i]=nostrilGuard(float2(.06,-.03),.16,.16,.17);
    float4 ref=float4(pigment(float3(.81,.66,.58)),1.f);
    float3 neck=float3(.62,.46,.34);
    if(i==12)values[i]=Y(blendNeckTone(neck,ref,0,0));
    if(i==13)values[i]=length(blendNeckTone(neck,ref,0,0));
    if(i==14)values[i]=length(blendNeckTone(neck,ref,1,1));
    if(i==15)values[i]=length(blendNeckTone(neck,0,0,1));
    if(i==16)values[i]=Y(blendNeckTone(neck,ref,0,1));
    if(i==17)values[i]=Y(blendNeckTone(.4f*neck,ref,0,1));
    if(i==18)values[i]=evenLight(.46,.50,.51,0);
    if(i==19)values[i]=evenLight(.54,.50,.49,0);
    if(i==20)values[i]=evenLight(.5,.5,.5,0);
    if(i==21)values[i]=evenLight(.46,.50,.51,.19);
    float3 yellow=reduceYellow(float3(.73,.62,.47));
    if(i==22)values[i]=Y(yellow);
    if(i==23)values[i]=yellow.b-yellow.g;
    if(i==24)values[i]=length(reduceYellow(float3(.62)));
    float3 beard=beardTint(float3(.45,.44,.46),ref);
    if(i==25)values[i]=Y(beard);
    if(i==26)values[i]=beard.r-beard.b;
    if(i==27)values[i]=length(beardTint(float3(.45,.44,.46),0));
    if(i==28)values[i]=length(beardTint(float3(.81,.66,.58),ref));
}
)metal"];
        auto lib=[dev newLibraryWithSource:src options:nil error:&err];
        if(!lib){NSLog(@"%@",err);return 3;}
        auto pipe=[dev newComputePipelineStateWithFunction:[lib newFunctionWithName:@"probeDetail"] error:&err];
        if(!pipe){NSLog(@"%@",err);return 4;}
        auto buf=[dev newBufferWithLength:29*sizeof(float) options:MTLResourceStorageModeShared];
        auto queue=[dev newCommandQueue];
        auto cmd=[queue commandBuffer];
        auto encoder=[cmd computeCommandEncoder];
        [encoder setComputePipelineState:pipe];
        [encoder setBuffer:buf offset:0 atIndex:0];
        luma::Layout layout{};
        layout.span=100;layout.across={1,0};
        layout.landmarks[33]=layout.landmarks[133]={-20,0};
        layout.landmarks[362]=layout.landmarks[263]={20,0};
        auto data=[dev newBufferWithBytes:&layout length:sizeof(layout) options:MTLResourceStorageModeShared];
        [encoder setBuffer:data offset:0 atIndex:1];
        [encoder dispatchThreads:MTLSizeMake(29,1,1) threadsPerThreadgroup:MTLSizeMake(8,1,1)];
        [encoder endEncoding];[cmd commit];[cmd waitUntilCompleted];
        if(cmd.status!=MTLCommandBufferStatusCompleted){NSLog(@"%@",cmd.error);return 5;}
        const float* v=(const float*)buf.contents;
        assert(v[0]>.005f && v[0]<.024f && v[1]==v[0]);
        assert(std::abs(v[0]+v[5])<1e-6f);
        for(int i:{2,3,4,6,7})assert(v[i]==0);
        assert(v[8]>.99f && v[9]==0 && v[10]==0 && v[11]==0);
        assert(std::abs(v[12])<1e-6f && v[13]>.001f && v[13]<.044f);
        assert(v[14]==0 && v[15]==0 && v[16]>.05f && v[17]<.2f*v[16]);
        assert(v[18]>.01f && fabsf(v[18]+v[19])<1e-5f && v[20]==0 && v[21]==0);
        assert(fabsf(v[22])<1e-6f && v[23]>.03f && v[24]==0);
        assert(fabsf(v[25])<1e-6f && v[26]>.01f && v[27]==0 && v[28]==0);
        puts("Signed light balance, edge rejection and luminance-neutral skin corrections passed");
        puts("Neck tone, luminance, jaw overlap, shadow and invalid reference passed");
        puts("Nostrils: dark opening protected, normal skin and distant shadows excluded");
        puts("Texture: face, neck, edge protection, no artificial detail and repair suppression passed");
    }
}
