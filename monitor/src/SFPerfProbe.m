#import "SFPerfProbe.h"
#import "SFLog.h"
#import <mach/mach.h>
#import <objc/runtime.h>
#import <UIKit/UIKit.h>

// tempo di disegno per classe (drawLayer:inContext: di UIView, scambiato solo a sonda accesa la prima volta)
static BOOL gOn;
static NSMutableDictionary<NSString *, NSNumber *> *gDrawBy, *gDrawN;
static IMP gOrigDraw;
static void SFPerfDrawLayer(id self, SEL _cmd, CALayer *layer, CGContextRef ctx) {
    CFTimeInterval t = CACurrentMediaTime();
    ((void (*)(id, SEL, CALayer *, CGContextRef))gOrigDraw)(self, _cmd, layer, ctx);
    if (!gOn || !gDrawBy) return;
    NSString *k = NSStringFromClass([self class]); double d = CACurrentMediaTime() - t;
    gDrawBy[k] = @(gDrawBy[k].doubleValue + d); gDrawN[k] = @(gDrawN[k].integerValue + 1);
}

static NSString *gTag;
static CFRunLoopObserverRef gObs;
static CFTimeInterval gFrameT0, gLastTs, gWin0;
static BOOL gInFrame;
static NSInteger gExpectedInterval;
enum { kMax = 400 };
static double gMain[kMax], gCb[kMax]; static int gN, gFrames, gSkips; static double gIntSum;
static int gDraws; static double gDrawPx, gDrawT;
static double gSecSum[7], gSecMax[7];

extern int gSFTraceViewsAlive;
static int cmpd(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return x < y ? -1 : x > y; }

static void SFPerfFlush(CFTimeInterval now) {
    if (gN == 0) return;
    double m[kMax], c[kMax]; memcpy(m, gMain, sizeof(double) * gN); memcpy(c, gCb, sizeof(double) * gN);
    qsort(m, gN, sizeof(double), cmpd); qsort(c, gN, sizeof(double), cmpd);
    double ms = 0, cs = 0; for (int i = 0; i < gN; i++) { ms += m[i]; cs += c[i]; }
    struct task_basic_info info; mach_msg_type_number_t sz = TASK_BASIC_INFO_COUNT;
    long rss = task_info(mach_task_self(), TASK_BASIC_INFO, (task_info_t)&info, &sz) == KERN_SUCCESS ? (long)(info.resident_size >> 20) : -1;
    double win = now - gWin0;
    SFLog(@"PERF %@ | fps %.1f (attesi %.0f) salti %d | main/frame avg %.1f p95 %.1f max %.1f ms | callback avg %.1f p95 %.1f ms | tracce %d ridisegni/s %.0f px/s | RSS %ld MB tracce vive %d",
          gTag ?: @"-", gFrames / win, 60.0 / MAX(1, gExpectedInterval), gSkips,
          ms / gN * 1000, m[(int)(gN * 0.95)] * 1000, m[gN - 1] * 1000, cs / gN * 1000, c[(int)(gN * 0.95)] * 1000,
          (int)lround(gDraws / win), gDrawPx / win, rss, gSFTraceViewsAlive);
    SFLog(@"PERF   pezzi ms medio/max: stato %.2f/%.1f numeri %.2f/%.1f layout %.2f/%.1f tracce %.2f/%.1f suoni %.2f/%.1f slow %.2f/%.1f registro(1 Hz) max %.1f | drawRect tracce %.2f ms/frame",
          gSecSum[0]/gN*1000, gSecMax[0]*1000, gSecSum[1]/gN*1000, gSecMax[1]*1000, gSecSum[2]/gN*1000, gSecMax[2]*1000,
          gSecSum[3]/gN*1000, gSecMax[3]*1000, gSecSum[4]/gN*1000, gSecMax[4]*1000, gSecSum[5]/gN*1000, gSecMax[5]*1000, gSecMax[6]*1000, gDrawT/gN*1000);
    if (gDrawBy.count) {
        NSArray *ks = [gDrawBy keysSortedByValueUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) { return [b compare:a]; }];
        NSMutableString *t = [NSMutableString string];
        for (NSUInteger i = 0; i < MIN((NSUInteger)6, ks.count); i++)
            [t appendFormat:@" %@ %.1f ms/s (%ld)", ks[i], gDrawBy[ks[i]].doubleValue / win * 1000, (long)gDrawN[ks[i]].integerValue];
        SFLog(@"PERF   disegno per classe:%@", t);
        [gDrawBy removeAllObjects]; [gDrawN removeAllObjects];
    }
    memset(gSecSum, 0, sizeof gSecSum); memset(gSecMax, 0, sizeof gSecMax); gDrawT = 0;
    gN = 0; gFrames = 0; gSkips = 0; gIntSum = 0; gDraws = 0; gDrawPx = 0; gWin0 = now;
}

static void SFPerfObserver(CFRunLoopObserverRef o, CFRunLoopActivity a, void *info) {
    if (!gInFrame) return;
    gInFrame = NO;
    if (gN > 0) gMain[gN - 1] = CACurrentMediaTime() - gFrameT0;
}

@implementation SFPerfProbe
+ (BOOL)enabled { return gOn; }
+ (void)setTag:(NSString *)tag { if (gOn) gTag = [tag copy]; }
+ (void)toggleWithTag:(NSString *)tag {
    gOn = !gOn; gTag = [tag copy];
    if (gOn && !gOrigDraw) {
        Method m = class_getInstanceMethod([UIView class], @selector(drawLayer:inContext:));
        if (m) { gOrigDraw = method_setImplementation(m, (IMP)SFPerfDrawLayer); gDrawBy = [NSMutableDictionary dictionary]; gDrawN = [NSMutableDictionary dictionary]; }
    }
    if (gOn && !gObs) {
        // dopo il commit di Core Animation (ordine 2000000): misura callback + layout + drawRect + commit
        gObs = CFRunLoopObserverCreate(NULL, kCFRunLoopBeforeWaiting, YES, 2100000, SFPerfObserver, NULL);
        CFRunLoopAddObserver(CFRunLoopGetMain(), gObs, kCFRunLoopCommonModes);
    }
    gN = 0; gFrames = 0; gSkips = 0; gLastTs = 0; gWin0 = CACurrentMediaTime(); gDraws = 0; gDrawPx = 0;
    SFLog(@"PERF sonda %@", gOn ? @"accesa" : @"spenta");
}
+ (void)frameBegin:(CADisplayLink *)link now:(CFTimeInterval)now {
    if (!gOn) return;
    if (gInFrame && gN > 0) gMain[gN - 1] = now - gFrameT0;   // nessuna attesa tra due frame: main sempre occupato
    gExpectedInterval = link.frameInterval;
    if (gLastTs > 0) {
        double dt = link.timestamp - gLastTs, exp = link.frameInterval / 60.0;
        if (dt > exp * 1.5) gSkips += (int)lround(dt / exp) - 1;
        gIntSum += dt;
    }
    gLastTs = link.timestamp; gFrames++;
    gFrameT0 = now; gInFrame = YES;
    if (now - gWin0 >= 5.0) SFPerfFlush(now);
}
+ (void)frameCallbackEnd:(CFTimeInterval)now {
    if (!gOn) return;
    if (gN < kMax) { gCb[gN] = now - gFrameT0; gMain[gN] = gCb[gN]; gN++; }
}
+ (void)countDraw:(int)kind columns:(double)px { if (gOn) { gDraws++; gDrawPx += px; } }
+ (void)section:(int)i since:(CFTimeInterval)t0 { if (gOn && i >= 0 && i < 7) { double d = CACurrentMediaTime() - t0; gSecSum[i] += d; if (d > gSecMax[i]) gSecMax[i] = d; } }
+ (void)drawCost:(CFTimeInterval)dt { if (gOn) gDrawT += dt; }
@end
