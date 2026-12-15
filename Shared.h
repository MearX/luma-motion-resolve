// Both Metal and C++ use the same layout. Coordinates are pixel centers, Y down.
struct Knobs {
    float amount, velvet, grain, spot, unify, milk, flush, evenness, fold, forehead;
    float taper, scale, width, curve, mandible, zygoma, vee, tip, hair;
    float iris, glint, browY, browArch, browInk, lip, eyeTilt, nose;
    float split, valley, lipWarmth;
    float neckSpot, shine, feather, textureBoost, neckBlend, deYellow, beard;
};
struct Layout {
    int w,h,srcPitch,dstPitch;
    int ox,oy,rw,rh;
    int view, detail, count; float chinTrust;
    P center, across;
    float span, angleFactor, turn, yaw;
    float pitch, tracking, cheekL, cheekR;
    P landmarks[478];
    P hull[48];
    float cheekTone[2][4];
    Knobs a;
};
struct Sample { int w,h,pitch,passes; P center,axis; };
