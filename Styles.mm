#import <Foundation/Foundation.h>
#include "Styles.hpp"
#include <stdexcept>
namespace luma {
namespace {
std::mutex writeLock;
NSString *pathFor(const std::string& folder,int index){
    if(index<0||index>=slotCount||folder.empty())throw std::runtime_error("风格位置不可用。");
    return [@(folder.c_str()) stringByAppendingPathComponent:[NSString stringWithFormat:@"style-%d.json",index+1]];
}
NSString *cleanName(const std::string &raw,int index){
    NSString *name=[@(raw.c_str()) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if(!name||name.length>64||[name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound)
        throw std::runtime_error("请使用简短的单行风格名称。");
    return name.length?name:@(defaultName(index).c_str());
}
float number(id obj,int minimum=0,int maximum=100){
    if(![obj isKindOfClass:NSNumber.class]||CFGetTypeID((__bridge CFTypeRef)obj)==CFBooleanGetTypeID())
        throw std::runtime_error("风格文件缺少数值。");
    double val=[obj doubleValue];
    if(!std::isfinite(val)||val<minimum-.0001||val>maximum+.0001)
        throw std::runtime_error("风格的参数超出范围。");
    return std::clamp(val,double(minimum),double(maximum))*.01;
}
void writeSlot(const std::string &folder,int index,const Style &value){
    @autoreleasepool {
        NSString *path=pathFor(folder,index);
        NSMutableDictionary *params=[NSMutableDictionary dictionary];
        for(auto &s:controls)if(s.section!=4)
            params[@(s.id)]=@(100.*number(@(100.*(value.k.*s.field)),s.min,s.max));
        NSDictionary *json=@{@"schema":@1,@"name":cleanName(value.name,index),@"steady":@(100.*number(@(value.steady*100.))),@"values":params};
        NSError *error=nil;
        NSData *data=[NSJSONSerialization dataWithJSONObject:json options:NSJSONWritingSortedKeys|NSJSONWritingPrettyPrinted error:&error];
        if(!data||![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&error]||
            ![data writeToFile:path options:NSDataWritingAtomic error:&error])
            throw std::runtime_error("保存失败，请检查用户资料库的写入权限和剩余空间。");
    }
}
}
StyleStore::StyleStore(std::string root):folder(std::move(root)){
    @autoreleasepool {
        if(folder.empty()){
            NSString *base=NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,NSUserDomainMask,YES).firstObject;
            if(base)folder=[base stringByAppendingPathComponent:@"Luma Studio/Motion/Styles"].fileSystemRepresentation;
        }
    }
}
Style StyleStore::read(int index)const{
    @autoreleasepool {
        NSString *path=pathFor(folder,index);
        Style value;value.name=defaultName(index);
        NSError *error=nil;
        NSData *data=[NSData dataWithContentsOfFile:path options:0 error:&error];
        if(!data){
            if([error.domain isEqualToString:NSCocoaErrorDomain]&&error.code==NSFileReadNoSuchFileError)return value;
            throw std::runtime_error("无法读取风格文件。");
        }
        id doc=data.length<=65536?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
        if(![doc isKindOfClass:NSDictionary.class]||![doc[@"schema"] isEqual:@1]||
           ![doc[@"name"] isKindOfClass:NSString.class]||![doc[@"values"] isKindOfClass:NSDictionary.class])
            throw std::runtime_error("风格文件格式无效，当前参数未更改。");
        value.name=cleanName([doc[@"name"] UTF8String],index).UTF8String;
        value.steady=number(doc[@"steady"]);
        for(auto &s:controls)if(s.section!=4)
            value.k.*s.field=number(doc[@"values"][@(s.id)],s.min,s.max);
        value.saved=true;
        return value;
    }
}
void StyleStore::save(int index,const Style &value)const{
    std::lock_guard<std::mutex> lock(writeLock);writeSlot(folder,index,value);
}
void StyleStore::rename(int index,const std::string &name)const{
    std::lock_guard<std::mutex> lock(writeLock);
    Style value=read(index);
    if(!value.saved)throw std::runtime_error("这里还没有风格。请先保存当前参数。");
    value.name=name;writeSlot(folder,index,value);
}
}
