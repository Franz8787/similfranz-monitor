// SFPerfProbe — misura del rendering del monitor (audit prestazioni 05/12), spenta di serie.
// Accesa da Mac: simulafranz-monitor://tap?key=PERF (di nuovo per spegnerla). Ogni 5 s scrive nel registro:
// fps reali (dai timestamp del CADisplayLink), lavoro del main thread per frame (callback + commit/drawRect fino
// all'attesa del run loop) medio/p95/max, frame saltati (intervallo > 1,5× l'atteso), ridisegni delle tracce e RSS.
#import <QuartzCore/QuartzCore.h>

@interface SFPerfProbe : NSObject
+ (BOOL)enabled;
+ (void)toggleWithTag:(NSString *)tag;
+ (void)setTag:(NSString *)tag;          // nome del layout/stato nelle righe del registro
+ (void)frameBegin:(CADisplayLink *)link now:(CFTimeInterval)now;
+ (void)frameCallbackEnd:(CFTimeInterval)now;
+ (void)countDraw:(int)kind columns:(double)px;
+ (void)section:(int)i since:(CFTimeInterval)t0;   // costo di un pezzo del frame (0 stato, 1 numeri, 2 layout, 3 tracce, 4 suoni, 5 slowTick, 6 registro della sessione)
+ (void)drawCost:(CFTimeInterval)dt;               // tempo speso in drawRect delle tracce   // 0 = traccia (TraceView), px = pixel ridisegnati
@end
