// SimulaFranz_Monitor — generatore pseudo-casuale con seme, IDENTICO a java.util.Random (LCG a 48 bit).
// Il cuore Android usa java.util.Random(seed): con lo stesso seme le sequenze coincidono, quindi preludi dei ritmi,
// varianti e test danno gli stessi risultati sull'iPad. Struttura C senza allocazioni (va bene nei cicli per campione).
// Uso: SFRandom r; SFRandomSeed(&r, 42); double x = SFRandomNextDouble(&r);
// Seme "casuale" (java.util.Random() senza argomenti): SFRandomSeedAuto(&r).
#ifndef SF_RANDOM_H
#define SF_RANDOM_H
#include <stdint.h>
#include <math.h>
#include <stdlib.h>
#include <mach/mach_time.h>

typedef struct {
    int64_t seed;
    double nextNextGaussian;
    int haveNextNextGaussian;
} SFRandom;

static const int64_t kSFRandomMult = 0x5DEECE66DLL;
static const int64_t kSFRandomMask = (1LL << 48) - 1;

static inline void SFRandomSeed(SFRandom *r, int64_t seed) {
    r->seed = (seed ^ kSFRandomMult) & kSFRandomMask;
    r->haveNextNextGaussian = 0; r->nextNextGaussian = 0;
}
static inline void SFRandomSeedAuto(SFRandom *r) {
    SFRandomSeed(r, (int64_t)(((uint64_t)arc4random() << 32) ^ (uint64_t)arc4random() ^ mach_absolute_time()));
}
// next(bits) di Java: risultato a 32 bit con segno
static inline int32_t SFRandomNext(SFRandom *r, int bits) {
    r->seed = (int64_t)(((uint64_t)r->seed * (uint64_t)kSFRandomMult + 0xBULL) & (uint64_t)kSFRandomMask);
    return (int32_t)(uint32_t)((uint64_t)r->seed >> (48 - bits));
}
static inline int32_t SFRandomNextInt32(SFRandom *r) { return SFRandomNext(r, 32); }
// nextInt(bound) di Java (bound > 0)
static inline int32_t SFRandomNextInt(SFRandom *r, int32_t bound) {
    if (bound <= 0) return 0;
    if ((bound & -bound) == bound) return (int32_t)(((int64_t)bound * (int64_t)SFRandomNext(r, 31)) >> 31);
    int32_t bits, val;
    do {
        bits = SFRandomNext(r, 31);
        val = bits % bound;
    } while ((int32_t)((uint32_t)bits - (uint32_t)val + (uint32_t)(bound - 1)) < 0);
    return val;
}
static inline int64_t SFRandomNextLong(SFRandom *r) {
    return (int64_t)(((uint64_t)(int64_t)SFRandomNext(r, 32) << 32) + (uint64_t)(int64_t)SFRandomNext(r, 32));
}
static inline int SFRandomNextBoolean(SFRandom *r) { return SFRandomNext(r, 1) != 0; }
static inline float SFRandomNextFloat(SFRandom *r) { return SFRandomNext(r, 24) / ((float)(1 << 24)); }
static inline double SFRandomNextDouble(SFRandom *r) {
    return (double)(((int64_t)SFRandomNext(r, 26) << 27) + SFRandomNext(r, 27)) * 0x1.0p-53;
}
static inline double SFRandomNextGaussian(SFRandom *r) {
    if (r->haveNextNextGaussian) { r->haveNextNextGaussian = 0; return r->nextNextGaussian; }
    double v1, v2, s;
    do {
        v1 = 2 * SFRandomNextDouble(r) - 1;
        v2 = 2 * SFRandomNextDouble(r) - 1;
        s = v1 * v1 + v2 * v2;
    } while (s >= 1 || s == 0);
    double multiplier = sqrt(-2 * log(s) / s);
    r->nextNextGaussian = v2 * multiplier; r->haveNextNextGaussian = 1;
    return v1 * multiplier;
}
#endif
