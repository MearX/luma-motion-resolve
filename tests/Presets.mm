#import <Foundation/Foundation.h>
#include "Styles.hpp"
#include <cassert>
#include <cstdio>
using namespace luma;

int main(int argc,char** argv){
    @autoreleasepool {
        if(argc!=2)return 2;
        StyleStore store(argv[1]);
        Options option;
        assert(option.k.beard==0 && option.k.evenness==portraitFinish(0).evenness);
        for(int n=0;n<3;n++){
            auto a=portraitFinish(n);
            for(auto& s:controls){
                float v=a.*s.field*100;
                assert(v>=s.min && v<=s.max && std::abs(v-std::round(v))<.0001f);
                if(s.section==2||s.section==3)assert(v==0);
            }
            if(n>0)assert(a.evenness>portraitFinish(n-1).evenness);
        }
        option.k.evenness=.51f;option.k.beard=.24f;option.k.deYellow=.22f;
        option.k.neckBlend=.53f;option.k.textureBoost=.37f;option.k.shine=.72f;option.k.neckSpot=1;option.k.spot=0;
        store.save(0,{"检查",option.k,option.steady,true});
        auto saved=store.read(0);
        assert(saved.k.neckBlend==.53f && saved.k.textureBoost==.37f && saved.saved && saved.k.shine==.72f && saved.k.neckSpot==1 && saved.k.spot==0);
        assert(saved.k.evenness==.51f && saved.k.beard==.24f && saved.k.deYellow==.22f);
        NSString* slot=[@(argv[1]) stringByAppendingPathComponent:@"style-1.json"];
        NSData* data=[NSData dataWithContentsOfFile:slot];
        NSMutableDictionary* json=[NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil];
        assert(!json[@"values"][@"handGuard"] && !json[@"values"][@"frameGuard"]);
        assert([json[@"values"][@"plump"] floatValue]==0);
        for(NSString *field in @[@"evenness",@"deYellow",@"beardFade"])[json[@"values"] removeObjectForKey:field];
        json[@"values"][@"plump"]=@31;
        [json[@"values"] removeObjectForKey:@"neckBlend"];
        json[@"values"][@"handGuard"]=@70;
        json[@"values"][@"frameGuard"]=@0;
        auto legacy=[NSJSONSerialization dataWithJSONObject:json options:0 error:nil];
        if(![legacy writeToFile:slot atomically:YES])return 6;
        auto migrated=store.read(0).k;
        assert(migrated.evenness==.31f && migrated.beard==0 && migrated.deYellow==0);
        assert(store.read(0).k.textureBoost==.37f && store.read(0).k.neckBlend==0);
        [json[@"values"] removeObjectForKey:@"handGuard"];
        [json[@"values"] removeObjectForKey:@"frameGuard"];
        [json[@"values"] removeObjectForKey:@"textureBoost"];
        NSData* v143=[NSJSONSerialization dataWithJSONObject:json options:0 error:nil];
        if(![v143 writeToFile:slot atomically:YES])return 5;
        auto before=store.read(0);
        assert(before.k.textureBoost==0 && before.k.neckSpot==1);
        [json[@"values"] removeObjectForKey:@"neckHeal"];
        json[@"values"][@"neckSpot"]=@65;
        json[@"values"][@"spot"]=@44;
        NSData* linked=[NSJSONSerialization dataWithJSONObject:json options:0 error:nil];
        if(![linked writeToFile:slot atomically:YES])return 4;
        assert(fabsf(store.read(0).k.neckSpot-.286f)<.0001f);
        for(NSString* key in @[@"shine",@"neckSpot",@"feather"])[json[@"values"] removeObjectForKey:key];
        NSData* old=[NSJSONSerialization dataWithJSONObject:json options:0 error:nil];
        if(![old writeToFile:slot atomically:YES])return 3;
        auto v=store.read(0);
        assert(v.saved && v.k.shine==0 && v.k.neckSpot==0 && v.k.feather==.5f);
        assert(v.k.spot==.44f && v.name=="检查");
        puts("New and legacy presets passed");
    }
}
