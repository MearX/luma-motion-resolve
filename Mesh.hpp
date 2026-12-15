#pragma once
#include <simd/simd.h>
#include <vector>
#include <string>
#include <array>
#include <memory>
#include <cmath>
#include <algorithm>
namespace luma {
using P=simd_float2;
using V=simd_float4;
inline P spin(P x){ return {-x.y,x.x}; }
struct Window { P center, axis; }; // axis spans one full side
struct Mesh {
    P p[478]; float confidence=0; float depth[478]{};
    float tilt=0, yaw=0, turn=0, gain=1, detail=1; int missed=0;
    V cheekTone[2]{}; // RGB and sample reliability for each cheek
    P chinEdge{}; float chinTrust=0;
};
struct Networks {
    struct Impl;
    std::unique_ptr<Impl> model;
    explicit Networks(std::string path);
    ~Networks();
    std::vector<Window> find(float *rgb,int width,int height,int mode);
    bool solve(float *rgb,Window window,Mesh &mesh);
};
}
