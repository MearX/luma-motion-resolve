#include <dlfcn.h>
#include <cstdio>
#include <cstring>
#include <ofxCore.h>
int main(int argc,char**argv){
 if(argc!=2)return 1;
 void* lib=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL);
 if(!lib){fprintf(stderr,"%s\n",dlerror());return 2;}
 auto n=(int(*)())dlsym(lib,"OfxGetNumberOfPlugins");
 auto get=(OfxPlugin*(*)(int))dlsym(lib,"OfxGetPlugin");
 if(!n||!get||n()!=1)return 3;
 OfxPlugin* fx=get(0);if(!fx||!fx->setHost||!fx->mainEntry)return 4;
 printf("%s %d.%d %s\n",fx->pluginIdentifier,fx->pluginVersionMajor,fx->pluginVersionMinor,fx->pluginApi);
 return strcmp(fx->pluginIdentifier,"studio.lumaportrait.resolve.motion149")!=0;
}
