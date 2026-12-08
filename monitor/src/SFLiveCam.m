// similFranz Monitor — «Sala» in diretta: vedi SFLiveCam.h e INVENTARIO_porting/SALA_IPAD.md.
// Porting di SFLiveCam.kt (Android). Differenze volute per l'iPad mini 1 (A5, 512 MB):
// - 320×240 di serie (taglio centrale del preset 352×288, senza ridimensionare: niente copie); 640×480 solo con ?size=640;
// - fotocamera con activeVideoMinFrameDuration = 1/8 s, fotogrammi in ritardo scartati, coda di cattura a priorità bassa;
// - JPEG con UIImageJPEGRepresentation (qualità 0,6) solo se qualcuno guarda; immagine già dritta (videoOrientation
//   della connessione = orientamento dello schermo), quindi X-SF-Rot = 0 (correggibile con sala_rotazione);
// - microfono con Audio Queue (16 kHz mono 16 bit, pezzi da 40 ms), sessione audio PlayAndRecord + MixWithOthers solo
//   mentre il microfono è acceso, poi si torna alla categoria di prima (SoundEngine usa Playback);
// - misura: ogni 10 s nel log fps catturati/inviati, ms di codifica, kB/s, CPU del processo; se il video pesa troppo
//   gli fps scendono (8 → 6 → 4 → 2) e, se non basta, la Sala passa a «solo audio» fino alla chiusura dei flussi.
// Richiede di linkare CoreMedia e CoreVideo (oltre ad AVFoundation, AudioToolbox, UIKit).
#import "SFLiveCam.h"
#import "SFLog.h"
#import "SoundEngine.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <QuartzCore/QuartzCore.h>
#include <sys/resource.h>

NSString *const SFLiveCamIndicatorNotification = @"SFLiveCamIndicatorNotification";
NSString *const SFLiveCamAudioOnlyKey = @"sala_solo_audio";
static NSString *const kRotationKey = @"sala_rotazione";       // gradi da far ruotare al browser (0 di serie)

static const double kRate = 16000.0;
static const UInt32 kChunk = 1280;                 // 40 ms di audio (640 campioni da 2 byte)
static const int kMaxFps = 8, kMinFps = 2;
static const double kMaxStreamS = 600.0;           // scadenza di un flusso: il controller lo riapre da solo
static const NSUInteger kAudioQueueMax = 25;       // al massimo 1 s di audio in memoria
static const double kEncodeBudget = 0.15;          // tempo di codifica sopportabile: 15 % di un core (A5: 2 core)
static NSString *const kBoundary = @"sfframe";

@interface SFLiveCam () <AVCaptureVideoDataOutputSampleBufferDelegate>
@end

static void SFLiveMicInput(void *ud, AudioQueueRef q, AudioQueueBufferRef b, const AudioTimeStamp *t,
                           UInt32 n, const AudioStreamPacketDescription *d);

@implementation SFLiveCam {
    NSCondition *_cond;                   // un solo lucchetto per tutto lo stato condiviso (+ attesa di fotogrammi/audio)
    dispatch_queue_t _ctl;                // accensione/spegnimento (seriale)
    dispatch_queue_t _capQ;               // fotogrammi della fotocamera (priorità bassa)
    NSInteger _videoUsers, _audioUsers, _audioGen;
    // fotocamera
    AVCaptureSession *_session;
    BOOL _camOn; NSString *_camError;
    NSData *_frame; uint64_t _frameSeq; int _frameW, _frameH, _luma;
    int _wantSize, _fps; double _lastFrameAt;
    BOOL _autoAudioOnly;                  // deciso dalla misura: video spento fino a quando la Sala non si chiude
    // microfono
    AudioQueueRef _aq; BOOL _micOn; NSString *_micError;
    NSMutableArray<NSData *> *_audioQ;
    NSString *_savedCategory; AVAudioSessionCategoryOptions _savedOptions;
    // misura
    uint64_t _framesCaptured, _framesEncoded, _framesSent, _audioBytesSent, _videoBytesSent;
    double _encodeTime;                   // secondi di codifica nella finestra corrente
    uint64_t _winCaptured, _winEncoded, _winSent, _winVBytes, _winABytes; double _winEncode, _winT0, _winCpu0;
    double _lastFpsMeasured, _lastSentFps, _lastEncodeMs, _lastCpu; int _overBudget;
    dispatch_source_t _meter;
    volatile int32_t _rotation;
}

+ (instancetype)shared {
    static SFLiveCam *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[SFLiveCam alloc] init]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _cond = [[NSCondition alloc] init];
        _ctl = dispatch_queue_create("it.simulafranz.live.ctl", DISPATCH_QUEUE_SERIAL);
        dispatch_set_target_queue(_ctl, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
        _capQ = dispatch_queue_create("it.simulafranz.live.cam", DISPATCH_QUEUE_SERIAL);
        dispatch_set_target_queue(_capQ, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
        _audioQ = [NSMutableArray array];
        _wantSize = 320; _fps = kMaxFps;
        _rotation = (int32_t)[[NSUserDefaults standardUserDefaults] integerForKey:kRotationKey];
    }
    return self;
}

#pragma mark - Avviso

- (void)changed {
    BOOL cam, mic;
    [_cond lock]; cam = _camOn || _videoUsers > 0; mic = _micOn || _audioUsers > 0; [_cond unlock];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.onIndicator) self.onIndicator(cam, mic);
        [[NSNotificationCenter defaultCenter] postNotificationName:SFLiveCamIndicatorNotification object:self
                                                          userInfo:@{@"camera": @(cam), @"mic": @(mic)}];
    });
}

#pragma mark - Permessi

static SLHTTPResponse *SFLiveErr(NSInteger status, NSString *code, NSString *msg) {
    return [SLHTTPResponse status:status json:@{@"ok": @NO, @"error": code, @"message": msg}];
}

- (NSString *)cameraPermission {
    AVAuthorizationStatus st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    return st == AVAuthorizationStatusAuthorized ? @"granted" : st == AVAuthorizationStatusNotDetermined ? @"ask" : @"denied";
}
- (NSString *)micPermission {
    AVAudioSessionRecordPermission p = [[AVAudioSession sharedInstance] recordPermission];
    return p == AVAudioSessionRecordPermissionGranted ? @"granted" : p == AVAudioSessionRecordPermissionUndetermined ? @"ask" : @"denied";
}

#pragma mark - API

- (SLHTTPResponse *)responseForKind:(NSString *)kind query:(NSString *)query
                            allowed:(BOOL (^)(void))allowed body:(SFLiveBody *)body {
    if (body) *body = nil;
    NSMutableDictionary *q = [NSMutableDictionary dictionary];
    for (NSString *kv in [query ?: @"" componentsSeparatedByString:@"&"]) {
        NSRange r = [kv rangeOfString:@"="];
        if (r.location != NSNotFound && r.location > 0) q[[kv substringToIndex:r.location]] = [kv substringFromIndex:r.location + 1];
    }
    if ([kind isEqualToString:@"status"]) return [SLHTTPResponse status:200 json:[self status]];

    if ([kind isEqualToString:@"video"]) {
        if (!body) return SFLiveErr(500, @"no_stream", @"risposta in streaming non disponibile");
        if ([[NSUserDefaults standardUserDefaults] boolForKey:SFLiveCamAudioOnlyKey])
            return SFLiveErr(409, @"audio_only", @"Su questo monitor la Sala è solo audio (impostazione del monitor): ascolta la sala con «Ascolta»");
        [_cond lock]; BOOL autoOff = _autoAudioOnly; NSInteger users = _videoUsers; [_cond unlock];
        if (autoOff) return SFLiveErr(409, @"audio_only", @"Il monitor non regge anche il video: per ora la Sala è solo audio");
        NSString *perm = [self cameraPermission];
        if (![perm isEqualToString:@"granted"]) {
            if ([perm isEqualToString:@"ask"]) {
                [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL ok) {
                    SFLog(@"sala: permesso fotocamera %@", ok ? @"concesso" : @"NEGATO"); }];
                return SFLiveErr(403, @"camera_permission", @"Sul monitor manca il permesso della fotocamera: tocca «OK» sul monitor");
            }
            return SFLiveErr(403, @"camera_permission", @"Fotocamera non permessa sul monitor: Impostazioni > Privacy > Fotocamera > similFranz Monitor");
        }
        if (users >= 2) return SFLiveErr(429, @"busy", @"video già aperto");
        if ([q[@"size"] isEqualToString:@"640"]) _wantSize = 640; else if (users == 0) _wantSize = 320;
        SLHTTPResponse *r = [SLHTTPResponse status:200 type:[@"multipart/x-mixed-replace; boundary=" stringByAppendingString:kBoundary] data:[NSData data]];
        r.extraHeaders = @{@"X-SF-Live": @"video"};
        __weak SFLiveCam *ws = self;
        *body = ^(SFLiveWrite write) { [ws runVideo:write allowed:allowed]; };
        return r;
    }
    if ([kind isEqualToString:@"audio"]) {
        if (!body) return SFLiveErr(500, @"no_stream", @"risposta in streaming non disponibile");
        NSString *perm = [self micPermission];
        if (![perm isEqualToString:@"granted"]) {
            if ([perm isEqualToString:@"ask"]) {
                [[AVAudioSession sharedInstance] requestRecordPermission:^(BOOL ok) {
                    SFLog(@"sala: permesso microfono %@", ok ? @"concesso" : @"NEGATO"); }];
                return SFLiveErr(403, @"mic_permission", @"Sul monitor manca il permesso del microfono: tocca «OK» sul monitor");
            }
            return SFLiveErr(403, @"mic_permission", @"Microfono non permesso sul monitor: Impostazioni > Privacy > Microfono > similFranz Monitor");
        }
        SLHTTPResponse *r = [SLHTTPResponse status:200 type:@"audio/L16; rate=16000; channels=1" data:[NSData data]];
        r.extraHeaders = @{@"X-SF-Live": @"audio", @"X-SF-Audio": @"s16le;16000;1"};
        __weak SFLiveCam *ws = self;
        *body = ^(SFLiveWrite write) { [ws runAudio:write allowed:allowed]; };
        return r;
    }
    return SFLiveErr(404, @"not_found", @"not found");
}

- (NSDictionary *)status {
    [_cond lock];
    NSDictionary *d = @{@"ok": @YES,
        @"camera_permission": @([[self cameraPermission] isEqualToString:@"granted"]),
        @"mic_permission": @([[self micPermission] isEqualToString:@"granted"]),
        @"camera_on": @(_camOn), @"mic_on": @(_micOn),
        @"camera_error": _camError ?: [NSNull null], @"mic_error": _micError ?: [NSNull null],
        @"video_users": @(_videoUsers), @"audio_users": @(_audioUsers),
        @"frames_sent": @(_framesSent), @"audio_bytes_sent": @(_audioBytesSent), @"video_bytes_sent": @(_videoBytesSent),
        @"size": [NSString stringWithFormat:@"%dx%d", _frameW, _frameH], @"luma": @(_luma),
        @"fps": @(_fps), @"fps_captured": @(_lastFpsMeasured), @"fps_sent": @(_lastSentFps),
        @"encode_ms": @(_lastEncodeMs), @"cpu_percent": @(_lastCpu),
        @"audio_only": @((BOOL)(_autoAudioOnly ||[[NSUserDefaults standardUserDefaults] boolForKey:SFLiveCamAudioOnlyKey])),
        @"audio": @"s16le;16000;1"};
    [_cond unlock];
    return d;
}

#pragma mark - Flussi (coda del flusso, priorità bassa)

- (void)runVideo:(SFLiveWrite)write allowed:(BOOL (^)(void))allowed {
    [_cond lock]; _videoUsers++; BOOL first = _videoUsers == 1; [_cond unlock];
    if (first) dispatch_async(_ctl, ^{ [self startCamera]; });
    [self changed];
    SFLog(@"sala: video aperto");
    double t0 = CACurrentMediaTime(), lastCheck = t0, lastAny = t0;
    uint64_t seen = UINT64_MAX;
    for (;;) {
        double now = CACurrentMediaTime();
        if (now - t0 > kMaxStreamS) break;
        if (now - lastCheck > 1.0) {
            lastCheck = now;
            if (allowed && !allowed()) { SFLog(@"sala: il controller non comanda più, video chiuso"); break; }
        }
        NSData *jpg = nil; BOOL stop = NO;
        [_cond lock];
        if (_frameSeq == seen) [_cond waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
        if (_frameSeq != seen) { jpg = _frame; seen = _frameSeq; }
        NSString *camErr = _camError; stop = _autoAudioOnly;
        [_cond unlock];
        if (stop) { SFLog(@"sala: video chiuso (solo audio: CPU)"); break; }
        if (!jpg) {
            if (camErr && CACurrentMediaTime() - lastAny > 3) break;      // fotocamera guasta: il controller lo dice
            if (CACurrentMediaTime() - lastAny > 8) break;
            continue;
        }
        lastAny = CACurrentMediaTime();
        NSString *h = [NSString stringWithFormat:@"--%@\r\nContent-Type: image/jpeg\r\nContent-Length: %lu\r\nX-SF-T: %lld\r\nX-SF-Rot: %d\r\n\r\n",
                       kBoundary, (unsigned long)jpg.length, (long long)([[NSDate date] timeIntervalSince1970] * 1000), (int)_rotation];
        NSMutableData *part = [NSMutableData dataWithCapacity:h.length + jpg.length + 2];
        [part appendData:[h dataUsingEncoding:NSASCIIStringEncoding]];
        [part appendData:jpg];
        [part appendBytes:"\r\n" length:2];
        if (!write(part)) break;                                         // client sparito / non legge da 5 s
        [_cond lock]; _framesSent++; _winSent++; _videoBytesSent += part.length; _winVBytes += part.length; uint64_t n = _framesSent; [_cond unlock];
        if (n % 80 == 1) SFLog(@"sala: %llu fotogrammi inviati (%lu byte l'ultimo, luminosità %d/255)", n, (unsigned long)jpg.length, _luma);
    }
    [_cond lock]; _videoUsers--; BOOL last = _videoUsers == 0; [_cond unlock];
    if (last) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), _ctl, ^{
        [self->_cond lock]; BOOL idle = self->_videoUsers == 0; [self->_cond unlock];
        if (idle) [self stopCamera];
    });
    SFLog(@"sala: video chiuso");
    [self changed];
}

- (void)runAudio:(SFLiveWrite)write allowed:(BOOL (^)(void))allowed {
    [_cond lock]; _audioGen++; NSInteger gen = _audioGen; _audioUsers++; BOOL first = _audioUsers == 1;
    [_audioQ removeAllObjects]; [_cond unlock];
    if (first) dispatch_async(_ctl, ^{ [self startMic]; });
    [self changed];
    SFLog(@"sala: audio aperto");
    double t0 = CACurrentMediaTime(), lastCheck = t0, silentSince = t0;
    for (;;) {
        double now = CACurrentMediaTime();
        if (now - t0 > kMaxStreamS) break;
        if (now - lastCheck > 1.0) {
            lastCheck = now;
            if (allowed && !allowed()) { SFLog(@"sala: il controller non comanda più, audio chiuso"); break; }
        }
        NSData *c = nil; BOOL newer;
        [_cond lock];
        newer = gen != _audioGen;                                    // un ascolto più recente prende il microfono
        if (!newer && !_audioQ.count) [_cond waitUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
        if (!newer && _audioQ.count) { c = _audioQ.firstObject; [_audioQ removeObjectAtIndex:0]; }
        NSString *err = _micError;
        [_cond unlock];
        if (newer) break;
        if (!c) { if (err || CACurrentMediaTime() - silentSince > 6) break; continue; }
        silentSince = CACurrentMediaTime();
        if (!write(c)) break;
        [_cond lock]; _audioBytesSent += c.length; _winABytes += c.length; [_cond unlock];
    }
    [_cond lock]; _audioUsers--; BOOL last = _audioUsers == 0; [_cond unlock];
    if (last) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), _ctl, ^{
        [self->_cond lock]; BOOL idle = self->_audioUsers == 0; [self->_cond unlock];
        if (idle) [self stopMic];
    });
    SFLog(@"sala: audio chiuso");
    [self changed];
}

- (void)stopAll {
    dispatch_async(_ctl, ^{ [self stopCamera]; [self stopMic]; });
}

#pragma mark - Fotocamera frontale (coda _ctl)

static AVCaptureDevice *SFFrontCamera(void) {
    for (AVCaptureDevice *d in [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo])
        if (d.position == AVCaptureDevicePositionFront) return d;
    return [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
}

- (void)setFps:(int)fps onDevice:(AVCaptureDevice *)dev {
    NSError *e = nil;
    if (![dev lockForConfiguration:&e]) { SFLog(@"sala: fps non impostati (%@)", e.localizedDescription); return; }
    CMTime want = CMTimeMake(1, fps);
    BOOL ok = NO;
    for (AVFrameRateRange *r in dev.activeFormat.videoSupportedFrameRateRanges)
        if (r.minFrameRate <= fps && fps <= r.maxFrameRate) ok = YES;
    if (ok) { dev.activeVideoMinFrameDuration = want; dev.activeVideoMaxFrameDuration = want; }
    [dev unlockForConfiguration];
    SFLog(@"sala: fotocamera a %d fps%@", fps, ok ? @"" : @" (solo scarto in software: gamma non supportata)");
}

- (void)startCamera {
    [_cond lock];
    if (_camOn || _videoUsers == 0) { [_cond unlock]; return; }
    _camOn = YES; _camError = nil; _fps = kMaxFps; int want = _wantSize;
    [_cond unlock];
    [self changed];
    [self startMeter];
    // orientamento dello schermo (letto sul main thread): l'immagine esce già dritta
    __block UIInterfaceOrientation io = UIInterfaceOrientationLandscapeRight;
    dispatch_sync(dispatch_get_main_queue(), ^{ io = [UIApplication sharedApplication].statusBarOrientation; });

    AVCaptureDevice *dev = SFFrontCamera();
    NSError *err = nil;
    AVCaptureDeviceInput *in = dev ? [AVCaptureDeviceInput deviceInputWithDevice:dev error:&err] : nil;
    if (!in) { [self camFail:[NSString stringWithFormat:@"fotocamera non aperta: %@", err.localizedDescription ?: @"nessuna fotocamera"]]; return; }
    AVCaptureSession *s = [[AVCaptureSession alloc] init];
    [s beginConfiguration];
    NSString *preset = want >= 640 ? AVCaptureSessionPreset640x480 : AVCaptureSessionPreset352x288;
    if (![s canSetSessionPreset:preset]) preset = want >= 640 ? AVCaptureSessionPresetMedium : AVCaptureSessionPresetLow;
    s.sessionPreset = preset;
    if (![s canAddInput:in]) { [s commitConfiguration]; [self camFail:@"ingresso della fotocamera rifiutato"]; return; }
    [s addInput:in];
    AVCaptureVideoDataOutput *out = [[AVCaptureVideoDataOutput alloc] init];
    out.alwaysDiscardsLateVideoFrames = YES;
    out.videoSettings = @{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)};
    [out setSampleBufferDelegate:self queue:_capQ];
    if (![s canAddOutput:out]) { [s commitConfiguration]; [self camFail:@"uscita della fotocamera rifiutata"]; return; }
    [s addOutput:out];
    AVCaptureConnection *c = [out connectionWithMediaType:AVMediaTypeVideo];
    if (c.isVideoOrientationSupported) c.videoOrientation = (AVCaptureVideoOrientation)io;   // stessi valori (lato del tasto Home)
    [s commitConfiguration];
    [self setFps:kMaxFps onDevice:dev];
    [_cond lock]; _session = s; _lastFrameAt = 0; [_cond unlock];
    [s startRunning];
    SFLog(@"sala: fotocamera frontale accesa (%@, uscita %d px, schermo %ld)", preset, want, (long)io);
}

- (void)camFail:(NSString *)why {
    SFLog(@"sala: %@", why);
    [_cond lock]; _camError = why; _camOn = NO; [_cond broadcast]; [_cond unlock];
    [self changed];
    [self stopMeterIfIdle];
}

- (void)stopCamera {
    [_cond lock];
    if (!_camOn) { [_cond unlock]; return; }
    _camOn = NO; AVCaptureSession *s = _session; _session = nil;
    _frame = nil; _frameSeq++;                              // niente fotogrammi vecchi in memoria
    _autoAudioOnly = NO;                                    // la prossima Sala riprova col video
    [_cond broadcast];
    [_cond unlock];
    [s stopRunning];
    for (AVCaptureOutput *o in s.outputs) if ([o isKindOfClass:[AVCaptureVideoDataOutput class]]) [(AVCaptureVideoDataOutput *)o setSampleBufferDelegate:nil queue:NULL];
    SFLog(@"sala: fotocamera spenta");
    [self changed];
    [self stopMeterIfIdle];
}

// coda _capQ (priorità bassa): un fotogramma ogni 1/fps, codificato solo se qualcuno guarda
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sb fromConnection:(AVCaptureConnection *)conn {
    double now = CACurrentMediaTime();
    [_cond lock];
    _framesCaptured++; _winCaptured++;
    BOOL want = _camOn && _videoUsers > 0 && !_autoAudioOnly && (now - _lastFrameAt) >= 0.8 / _fps;
    int ws = _wantSize;
    if (want) _lastFrameAt = now;
    [_cond unlock];
    if (!want) return;

    CVImageBufferRef px = CMSampleBufferGetImageBuffer(sb);
    if (!px) return;
    double t0 = CACurrentMediaTime();
    CVPixelBufferLockBaseAddress(px, kCVPixelBufferLock_ReadOnly);
    size_t W = CVPixelBufferGetWidth(px), H = CVPixelBufferGetHeight(px), bpr = CVPixelBufferGetBytesPerRow(px);
    uint8_t *base = CVPixelBufferGetBaseAddress(px);
    // taglio centrale 4:3 della misura voluta (352×288 -> 320×240) senza copiare: si sposta solo l'origine
    size_t w = MIN(W, (size_t)ws), h = MIN(H, (size_t)(ws * 3 / 4));
    size_t x0 = (W - w) / 2, y0 = (H - h) / 2;
    uint8_t *org = base + y0 * bpr + x0 * 4;
    // luminosità media (per la verifica: sala buia o obiettivo coperto)
    unsigned long sum = 0, n = 0;
    for (size_t y = 0; y < h; y += 16) for (size_t x = 0; x < w; x += 16) { uint8_t *p = org + y * bpr + x * 4; sum += (p[0] + 2 * p[1] + p[2]) >> 2; n++; }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(org, w, h, 8, bpr, cs, kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst);
    CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
    CVPixelBufferUnlockBaseAddress(px, kCVPixelBufferLock_ReadOnly);
    NSData *jpg = nil;
    if (img) {
        @autoreleasepool { jpg = UIImageJPEGRepresentation([UIImage imageWithCGImage:img], 0.6); }
        CGImageRelease(img);
    }
    if (ctx) CGContextRelease(ctx);
    CGColorSpaceRelease(cs);
    double dt = CACurrentMediaTime() - t0;
    [_cond lock];
    if (jpg) { _frame = jpg; _frameSeq++; _frameW = (int)w; _frameH = (int)h; _luma = n ? (int)(sum / n) : 0; }
    else _camError = @"conversione JPEG non riuscita";
    _framesEncoded++; _winEncoded++; _encodeTime += dt; _winEncode += dt;
    [_cond broadcast];
    [_cond unlock];
}

#pragma mark - Microfono (Audio Queue 16 kHz mono, in memoria)

- (void)startMic {
    [_cond lock];
    if (_micOn || _audioUsers == 0) { [_cond unlock]; return; }
    _micOn = YES; _micError = nil;
    [_cond unlock];
    [self changed];
    [self startMeter];
    // iPAD (05/12, «si disattiva l'audio»): la sessione audio è una sola, di SoundEngine: PlayAndRecord + DefaultToSpeaker +
    // MixWithOthers mentre il microfono è acceso; SoundEngine riavvia la sua AudioQueue (i suoni restano sull'altoparlante)
    [SoundEngine setRecordingMode:YES];
    _savedCategory = @"sala";
    AudioStreamBasicDescription f = {0};
    f.mSampleRate = kRate; f.mFormatID = kAudioFormatLinearPCM;
    f.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;   // little-endian (ARM)
    f.mChannelsPerFrame = 1; f.mBitsPerChannel = 16; f.mBytesPerFrame = 2; f.mFramesPerPacket = 1; f.mBytesPerPacket = 2;
    AudioQueueRef q = NULL;
    OSStatus st = AudioQueueNewInput(&f, SFLiveMicInput, (__bridge void *)self, NULL, kCFRunLoopCommonModes, 0, &q);
    if (st != noErr || !q) { [self micFail:[NSString stringWithFormat:@"microfono non disponibile (%d)", (int)st]]; return; }
    for (int i = 0; i < 4; i++) {
        AudioQueueBufferRef b = NULL;
        if (AudioQueueAllocateBuffer(q, kChunk, &b) == noErr) AudioQueueEnqueueBuffer(q, b, 0, NULL);
    }
    st = AudioQueueStart(q, NULL);
    if (st != noErr) { AudioQueueDispose(q, true); [self micFail:[NSString stringWithFormat:@"microfono non avviato (%d)", (int)st]]; return; }
    [_cond lock]; _aq = q; [_cond unlock];
    SFLog(@"sala: microfono acceso (16 kHz mono)");
}

- (void)micInput:(AudioQueueRef)q buffer:(AudioQueueBufferRef)b {
    NSData *c = b->mAudioDataByteSize ? [NSData dataWithBytes:b->mAudioData length:b->mAudioDataByteSize] : nil;
    [_cond lock];
    BOOL on = _micOn;
    if (on && c) {
        if (_audioQ.count >= kAudioQueueMax) [_audioQ removeObjectAtIndex:0];      // chi resta indietro perde il più vecchio
        [_audioQ addObject:c];
        [_cond broadcast];
    }
    [_cond unlock];
    if (on) AudioQueueEnqueueBuffer(q, b, 0, NULL);
}

static void SFLiveMicInput(void *ud, AudioQueueRef q, AudioQueueBufferRef b, const AudioTimeStamp *t,
                           UInt32 n, const AudioStreamPacketDescription *d) {
    [(__bridge SFLiveCam *)ud micInput:q buffer:b];
}

- (void)micFail:(NSString *)why {
    SFLog(@"sala: %@", why);
    [_cond lock]; _micError = why; _micOn = NO; [_cond broadcast]; [_cond unlock];
    [self restoreAudioSession];
    [self changed];
    [self stopMeterIfIdle];
}

- (void)restoreAudioSession {
    if (!_savedCategory) return;
    _savedCategory = nil;
    [SoundEngine setRecordingMode:NO];          // di nuovo Playback, mai setActive:NO; SoundEngine riavvia i suoni
}

- (void)stopMic {
    [_cond lock];
    if (!_micOn) { [_cond unlock]; return; }
    _micOn = NO; AudioQueueRef q = _aq; _aq = NULL;
    [_audioQ removeAllObjects];
    [_cond broadcast];
    [_cond unlock];
    if (q) { AudioQueueStop(q, true); AudioQueueDispose(q, true); }
    [self restoreAudioSession];
    SFLog(@"sala: microfono spento");
    [self changed];
    [self stopMeterIfIdle];
}

#pragma mark - Misura (ogni 10 s mentre la Sala è accesa)

static double SFProcessCPUSeconds(void) {
    struct rusage ru; if (getrusage(RUSAGE_SELF, &ru) != 0) return 0;
    return ru.ru_utime.tv_sec + ru.ru_utime.tv_usec / 1e6 + ru.ru_stime.tv_sec + ru.ru_stime.tv_usec / 1e6;
}

- (void)startMeter {
    if (_meter) return;                                     // coda _ctl
    _winT0 = CACurrentMediaTime(); _winCpu0 = SFProcessCPUSeconds();
    [_cond lock]; _winCaptured = _winEncoded = _winSent = _winVBytes = _winABytes = 0; _winEncode = 0; _overBudget = 0; [_cond unlock];
    _meter = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _ctl);
    dispatch_source_set_timer(_meter, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), 10 * NSEC_PER_SEC, NSEC_PER_SEC);
    __weak SFLiveCam *ws = self;
    dispatch_source_set_event_handler(_meter, ^{ [ws meterTick]; });
    dispatch_resume(_meter);
}

- (void)stopMeterIfIdle {
    [_cond lock]; BOOL idle = !_camOn && !_micOn; [_cond unlock];
    if (idle && _meter) { dispatch_source_cancel(_meter); _meter = nil; }
}

- (void)meterTick {
    double now = CACurrentMediaTime(), cpu = SFProcessCPUSeconds(), span = MAX(0.5, now - _winT0);
    double cpuPct = (cpu - _winCpu0) / span * 100.0;        // % di UN core (A5: 2 core, quindi fino a 200 %)
    _winT0 = now; _winCpu0 = cpu;
    [_cond lock];
    double fpsCap = _winCaptured / span, fpsSent = _winSent / span, encMs = _winEncoded ? _winEncode / _winEncoded * 1000 : 0;
    double encShare = _winEncode / span, vkBs = _winVBytes / span / 1024, akBs = _winABytes / span / 1024;
    _winCaptured = _winEncoded = _winSent = _winVBytes = _winABytes = 0; _winEncode = 0;
    _lastFpsMeasured = round(fpsCap * 10) / 10; _lastSentFps = round(fpsSent * 10) / 10; _lastEncodeMs = round(encMs * 10) / 10; _lastCpu = round(cpuPct);
    BOOL cam = _camOn; int fps = _fps;
    // adattamento: codifica oltre il 15 % di un core o processo oltre il 120 % per due finestre di fila -> meno fps;
    // già al minimo -> solo audio fino a quando la Sala non si chiude (i flussi video finiscono con un messaggio chiaro)
    BOOL heavy = cam && (encShare > kEncodeBudget || cpuPct > 120);
    _overBudget = heavy ? _overBudget + 1 : 0;
    int newFps = fps; BOOL goAudioOnly = NO;
    if (_overBudget >= 2) {
        _overBudget = 0;
        if (fps > kMinFps) newFps = MAX(kMinFps, fps - 2); else { _autoAudioOnly = YES; goAudioOnly = YES; [_cond broadcast]; }
        _fps = newFps;
    }
    AVCaptureSession *s = _session;
    [_cond unlock];
    SFLog(@"sala: misura %.0fs — video %@ (%.1f fps catturati, %.1f inviati, codifica %.1f ms = %.0f%% core, %.1f kB/s), audio %.1f kB/s, CPU app %.0f%%",
          span, cam ? @"acceso" : @"spento", fpsCap, fpsSent, encMs, encShare * 100, vkBs, akBs, cpuPct);
    if (newFps != fps) {
        SFLog(@"sala: troppo carico, scendo a %d fps", newFps);
        for (AVCaptureInput *i in s.inputs) if ([i isKindOfClass:[AVCaptureDeviceInput class]]) [self setFps:newFps onDevice:((AVCaptureDeviceInput *)i).device];
    }
    if (goAudioOnly) SFLog(@"sala: il video pesa troppo anche a %d fps: Sala solo audio fino alla chiusura", kMinFps);
}

@end

#pragma mark - Avviso a schermo

@implementation SFLiveBadge {
    UILabel *_what;
    NSTimer *_timer;
}

+ (instancetype)badgeInView:(UIView *)root {
    const CGFloat W = 96, H = 29;
    SFLiveBadge *b = [[SFLiveBadge alloc] initWithFrame:CGRectMake(root.bounds.size.width - W - 4, 2, W, H)];
    b.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;
    [root addSubview:b];
    return b;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor colorWithRed:0.10 green:0.02 blue:0.02 alpha:0.88];
        self.layer.cornerRadius = 6; self.layer.borderWidth = 1;
        self.layer.borderColor = [UIColor colorWithRed:0.95 green:0.20 blue:0.20 alpha:1].CGColor;
        self.userInteractionEnabled = NO;
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(7, 5, 8, 8)];
        dot.backgroundColor = [UIColor colorWithRed:1 green:0.18 blue:0.18 alpha:1]; dot.layer.cornerRadius = 4;
        [self addSubview:dot];
        UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(19, 1, 74, 15)];
        t.text = @"IN DIRETTA"; t.font = [UIFont boldSystemFontOfSize:11];
        t.textColor = [UIColor colorWithRed:1 green:0.45 blue:0.45 alpha:1];
        t.adjustsFontSizeToFitWidth = YES; t.minimumScaleFactor = 0.7;
        [self addSubview:t];
        _what = [[UILabel alloc] initWithFrame:CGRectMake(7, 15, 86, 12)];
        _what.font = [UIFont systemFontOfSize:9]; _what.textColor = [UIColor colorWithWhite:0.85 alpha:1];
        _what.adjustsFontSizeToFitWidth = YES; _what.minimumScaleFactor = 0.7;
        [self addSubview:_what];
        self.hidden = YES;
        self.accessibilityIdentifier = @"live.badge";
    }
    return self;
}

- (void)showCamera:(BOOL)camera mic:(BOOL)mic {
    BOOL on = camera || mic;
    _what.text = camera && mic ? @"Sala: video e audio" : camera ? @"Sala: video" : @"Sala: audio";
    if (on && self.hidden) SFLog(@"sala: avviso IN DIRETTA a schermo (%@)", _what.text);
    self.hidden = !on;
    if (on) {
        [self.superview bringSubviewToFront:self];
        if (!_timer) {     // sopra anche alle finestre aperte dopo (blocco senza ciclo di riferimenti: timer invalidato allo spegnimento)
            __weak SFLiveBadge *ws = self;
            _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:[NSBlockOperation blockOperationWithBlock:^{
                SFLiveBadge *s = ws; [s.superview bringSubviewToFront:s]; }] selector:@selector(main) userInfo:nil repeats:YES];
        }
    } else { [_timer invalidate]; _timer = nil; }
}

- (void)removeFromSuperview { [_timer invalidate]; _timer = nil; [super removeFromSuperview]; }

@end
