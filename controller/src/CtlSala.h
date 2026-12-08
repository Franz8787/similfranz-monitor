// similFranz Controller — «Sala» in diretta: video (MJPEG) e audio (PCM 16 bit mono 16 kHz) dalla fotocamera e dal microfono
// del monitor. SOLO DIRETTA: niente registrato, niente su disco. Portato da CtlSala.kt (trasporto: vedi CtlSala.m).
#import <UIKit/UIKit.h>
@class CtlModel;

@interface CtlSala : NSObject
- (instancetype)initWithModel:(CtlModel *)m;
@property (nonatomic, readonly) BOOL videoOn, audioOn, videoWaiting, audioWaiting;
@property (nonatomic, readonly) double volume;                       // 0…1
@property (nonatomic) BOOL lowQuality;                               // 320×240
@property (nonatomic, readonly, copy) NSString *videoError, *audioError;
@property (nonatomic, readonly) double fps, kbps, audioKbps, audioLevel;
@property (nonatomic, readonly) long long delayMs, audioBufMs, framesGot, audioBytesGot;
@property (nonatomic, copy) void (^onFrame)(UIImage *frame);        // main thread
@property (nonatomic, copy) void (^onChange)(void);                 // main thread
@property (nonatomic, copy) void (^onClosed)(NSString *why);        // main thread: chiusura da sola
- (void)startVideo;
- (void)stopVideo;
- (void)restartVideo;
- (void)retryVideo;
- (void)setAudio:(BOOL)on;
- (void)setVolume:(double)v;
- (void)stopAll;
@end
