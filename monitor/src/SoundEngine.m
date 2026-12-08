#import "SoundEngine.h"
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#include <pthread.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#import "SFLog.h"
#import "SFAlarmProfiles.h"

#define SR        22050.0
#define FRAMES    384          // ~17 ms per buffer: bip del battito in sincrono con il QRS (latenza ~50 ms)
#define NBUF      3
#define MAXVOICE  12

typedef enum { VTone = 1, VNoise = 2 } VKind;

typedef struct {
    VKind kind;
    double freq, phase, amp;
    long pos, len;             // campioni
    double attack, release;    // campioni
    double decayTau;           // per rumore: costante di decadimento (campioni)
    double harm2, harm3;       // armoniche (timbro del bip del profilo)
    double lp;                 // stato filtro
    BOOL click;
} Voice;

@implementation SoundEngine {
    AudioQueueRef _queue;
    AudioQueueBufferRef _bufs[NBUF];
    pthread_mutex_t _lock;
    Voice _voices[MAXVOICE];
    // allarme (sequenziato nel thread audio, preciso al campione)
    SFAlarmSound _alarm;
    long _alarmPos;
    // pompa
    BOOL _pump;
    double _pumpPressure, _pumpPhase, _pumpEnv, _pumpLP;
    unsigned int _rng;
    double _master;
    // defibrillatore
    NSInteger _dTone; double _dProg, _dPhase, _dEnv; long _dPos;
    double _gain[SFVolCount];          // volumi per canale
    SFSoundProfile _prof;              // profilo sonoro del layout (melodie d'allarme, bip del battito)
    NSString *_profLayout;
    // AUDIT BATTERIA (05/12): coda in pausa dopo kIdlePause s di silenzio (mediaserverd ~15 % di CPU anche senza suoni);
    // riparte al primo suono. _paused solo sul main thread, _lastAudible scritto dal thread audio
    BOOL _paused;
    volatile double _lastAudible;
}

static const double kIdlePause = 6.0;   // > un battito a 10/min: il bip del QRS non trova quasi mai la coda in pausa

#pragma mark - Avvio

- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutex_init(&_lock, NULL);
        _rng = 22222; _master = 0.7;
        _prof = SFSoundProfileForLayout(@"generic_icu");
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        for (int c = 0; c < SFVolCount; c++) {
            id v = [ud objectForKey:[NSString stringWithFormat:@"sf_vol_%d", c]];
            _gain[c] = v ? MAX(0, MIN(1, [v doubleValue])) : 1.0;
        }
    }
    return self;
}

static void SFCallback(void *user, AudioQueueRef q, AudioQueueBufferRef buf);

#pragma mark - Sessione audio unica (iPAD 05/12)

static __weak SoundEngine *gSFEngine;
static BOOL gSFMic, gSFRestartPending, gSFObservers;

// Playback: suona anche con l'interruttore laterale in "silenzioso" (come un monitor reale). Con la Sala: PlayAndRecord,
// mescolato, sull'altoparlante (mai il ricevitore dell'orecchio, che sull'iPad non c'è ma abbasserebbe il percorso).
+ (void)applySession {
    @synchronized ([SoundEngine class]) {
        AVAudioSession *as = [AVAudioSession sharedInstance];
        NSError *e = nil;
        BOOL ok = gSFMic ? [as setCategory:AVAudioSessionCategoryPlayAndRecord
                                withOptions:AVAudioSessionCategoryOptionMixWithOthers | AVAudioSessionCategoryOptionDefaultToSpeaker error:&e]
                         : [as setCategory:AVAudioSessionCategoryPlayback error:&e];
        if (!ok) SFLog(@"audio: setCategory errore %@", e);
        if (![as setActive:YES error:&e]) SFLog(@"audio: setActive errore %@", e);
        if (gSFMic && ![as overrideOutputAudioPort:AVAudioSessionPortOverrideSpeaker error:&e]) SFLog(@"audio: override altoparlante errore %@", e);
        SFLog(@"audio: sessione %@ route=%@ volume di sistema=%.2f", gSFMic ? @"PlayAndRecord (Sala)" : @"Playback",
              as.currentRoute.outputs.firstObject.portType, as.outputVolume);
    }
}

+ (void)setRecordingMode:(BOOL)mic {
    @synchronized ([SoundEngine class]) { gSFMic = mic; }
    [self applySession];
    [self scheduleRestart:mic ? @"sala: microfono acceso" : @"sala: microfono spento"];
}

// riavvio dell'AudioQueue sul main thread, raccolto: più notifiche ravvicinate = un solo riavvio
+ (void)scheduleRestart:(NSString *)why {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gSFRestartPending) return;
        gSFRestartPending = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            gSFRestartPending = NO;
            SoundEngine *e = gSFEngine; if (!e) return;
            SFLog(@"audio: riavvio dell'AudioQueue (%@)", why);
            [e stop]; [e start];
        });
    });
}

+ (void)installObservers {
    if (gSFObservers) return;
    gSFObservers = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserverForName:AVAudioSessionInterruptionNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        NSUInteger type = [n.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
        SFLog(@"audio: interruzione %@", type == AVAudioSessionInterruptionTypeBegan ? @"iniziata" : @"finita");
        if (type == AVAudioSessionInterruptionTypeEnded) { [SoundEngine applySession]; [SoundEngine scheduleRestart:@"fine interruzione"]; }
    }];
    [nc addObserverForName:AVAudioSessionRouteChangeNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        NSUInteger reason = [n.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue];
        AVAudioSession *as = [AVAudioSession sharedInstance];
        NSString *port = as.currentRoute.outputs.firstObject.portType;
        SFLog(@"audio: cambio di percorso (motivo %lu) route=%@", (unsigned long)reason, port);
        if (reason == AVAudioSessionRouteChangeReasonRouteConfigurationChange) return;
        // con la Sala accesa l'uscita deve restare l'altoparlante (non il ricevitore)
        if (gSFMic && [port isEqualToString:AVAudioSessionPortBuiltInReceiver]) [as overrideOutputAudioPort:AVAudioSessionPortOverrideSpeaker error:NULL];
        SoundEngine *e = gSFEngine;
        UInt32 running = 0, sz = sizeof(running);
        if (e && e->_queue) AudioQueueGetProperty(e->_queue, kAudioQueueProperty_IsRunning, &running, &sz);
        if (!running) [SoundEngine scheduleRestart:@"cambio di percorso"];
    }];
    [nc addObserverForName:AVAudioSessionMediaServicesWereResetNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
        SFLog(@"audio: servizi multimediali riavviati dal sistema");
        [SoundEngine applySession]; [SoundEngine scheduleRestart:@"servizi multimediali"];
    }];
}

- (BOOL)start {
    if (_running) return YES;
    gSFEngine = self;
    [SoundEngine installObservers];
    [SoundEngine applySession];

    AudioStreamBasicDescription f = {0};
    f.mSampleRate = SR;
    f.mFormatID = kAudioFormatLinearPCM;
    f.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
    f.mBytesPerPacket = 2; f.mFramesPerPacket = 1; f.mBytesPerFrame = 2;
    f.mChannelsPerFrame = 1; f.mBitsPerChannel = 16;
    OSStatus st = AudioQueueNewOutput(&f, SFCallback, (__bridge void *)self, NULL, NULL, 0, &_queue);
    if (st != noErr) { _lastError = [NSString stringWithFormat:@"AudioQueueNewOutput %d", (int)st]; SFLog(@"audio: %@", _lastError); return NO; }
    for (int i = 0; i < NBUF; i++) {
        AudioQueueAllocateBuffer(_queue, FRAMES * 2, &_bufs[i]);
        SFCallback((__bridge void *)self, _queue, _bufs[i]);       // pre-riempimento
    }
    AudioQueueSetParameter(_queue, kAudioQueueParam_Volume, 1.0);
    st = AudioQueueStart(_queue, NULL);
    if (st != noErr) { _lastError = [NSString stringWithFormat:@"AudioQueueStart %d", (int)st]; SFLog(@"audio: %@", _lastError);
                       AudioQueueDispose(_queue, true); _queue = NULL; return NO; }
    _running = YES; _lastError = nil; _paused = NO; _lastAudible = CACurrentMediaTime();
    SFLog(@"audio: AudioQueue avviata (%.0f Hz)", SR);
    return YES;
}

- (void)stop {
    if (!_queue) { _running = NO; return; }
    AudioQueueStop(_queue, true);
    AudioQueueDispose(_queue, true);
    _queue = NULL; _running = NO; _paused = NO;
}

// AUDIT BATTERIA (05/12): pausa della coda dopo kIdlePause s senza suoni (chiamata dal main thread 4 volte al secondo)
- (void)idleTick:(double)now {
    if (!_running || _paused || !_queue) return;
    if (now - _lastAudible < kIdlePause) return;
    if (AudioQueuePause(_queue) == noErr) _paused = YES;
}

// primo suono dopo la pausa: la coda riparte (sul main thread; i comandi arrivano già da lì)
- (void)wake {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ [self wake]; }); return; }
    _lastAudible = CACurrentMediaTime();
    if (!_paused || !_queue) return;
    _paused = NO;
    OSStatus st = AudioQueueStart(_queue, NULL);
    if (st != noErr) { SFLog(@"audio: ripresa dalla pausa fallita (%d)", (int)st); [SoundEngine scheduleRestart:@"ripresa dalla pausa"]; }
}

- (void)dealloc { [self stop]; pthread_mutex_destroy(&_lock); }

- (void)setVolume:(double)v { _master = MAX(0, MIN(1, v)); }
- (double)volume { return _master; }

#pragma mark - Comandi (main thread)

- (void)addVoice:(Voice)v {
    pthread_mutex_lock(&_lock);
    for (int i = 0; i < MAXVOICE; i++) if (_voices[i].kind == 0) { _voices[i] = v; break; }
    pthread_mutex_unlock(&_lock);
    [self wake];
}

+ (double)beepFrequencyForSpO2:(NSInteger)spo2 {
    // ~1/3 di semitono per punto di SpO2: 100% = 880 Hz, 90% ≈ 698 Hz, 80% ≈ 554 Hz, 70% ≈ 440 Hz
    double s = MAX(50, MIN(100, spo2));
    return 880.0 * pow(2.0, (s - 100.0) / 30.0);
}

// profilo sonoro del layout attivo: melodie d'allarme e bip del battito come il dispositivo (SFAlarmProfiles)
- (void)setLayoutProfile:(NSString *)layout {
    if (layout == _profLayout || [layout isEqualToString:_profLayout]) return;
    SFSoundProfile p = SFSoundProfileForLayout(layout);
    pthread_mutex_lock(&_lock);
    BOOL changed = strcmp(p.key, _prof.key) != 0;
    _prof = p; if (changed) _alarmPos = 0;
    pthread_mutex_unlock(&_lock);
    _profLayout = [layout copy];
    if (changed) SFLog(@"audio: profilo sonoro %s (layout %@)", p.key, layout);
}
- (NSString *)profileKey { pthread_mutex_lock(&_lock); NSString *k = [NSString stringWithUTF8String:_prof.key]; pthread_mutex_unlock(&_lock); return k; }
- (SFSoundProfile)profile { pthread_mutex_lock(&_lock); SFSoundProfile p = _prof; pthread_mutex_unlock(&_lock); return p; }

- (void)beatBeepFromECG:(BOOL)ecg spo2:(NSInteger)spo2 valid:(BOOL)valid {
    pthread_mutex_lock(&_lock); SFSoundProfile p = _prof; pthread_mutex_unlock(&_lock);
    Voice v = {0};
    v.kind = VTone; v.freq = SFProfileBeepHz(&p, spo2, valid); v.amp = 0.45 * _gain[ecg ? SFVolBeepECG : SFVolBeepSpO2];
    v.harm2 = p.qrsHarm2; v.harm3 = p.qrsHarm3;
    v.len = (long)(p.qrsSec * SR); v.attack = 0.004 * SR; v.release = MIN(0.025, p.qrsSec * 0.4) * SR;
    [self addVoice:v];
}

- (double)gainFor:(SFVolChannel)c { return (c >= 0 && c < SFVolCount) ? _gain[c] : 1.0; }
- (void)setGain:(double)g forChannel:(SFVolChannel)c {
    if (c < 0 || c >= SFVolCount) return;
    pthread_mutex_lock(&_lock); _gain[c] = MAX(0, MIN(1, g)); pthread_mutex_unlock(&_lock);
    [[NSUserDefaults standardUserDefaults] setObject:@(_gain[c]) forKey:[NSString stringWithFormat:@"sf_vol_%d", (int)c]];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
+ (NSString *)nameForChannel:(SFVolChannel)c {
    return @[@"Bip ECG (QRS)", @"Bip SpO2 (polso)", @"Allarmi", @"Suoni del monitor (NIBP, carica, scarica)", @"Istruzioni vocali"][(NSUInteger)c];
}
- (void)beepWithFrequency:(double)hz { [self beepWithFrequency:hz fromECG:YES]; }
- (void)beepWithFrequency:(double)hz fromECG:(BOOL)ecg {
    Voice v = {0};
    v.kind = VTone; v.freq = hz; v.amp = 0.45 * _gain[ecg ? SFVolBeepECG : SFVolBeepSpO2];
    v.len = (long)(0.075 * SR); v.attack = 0.004 * SR; v.release = 0.025 * SR;
    [self addVoice:v];
}

- (void)setAlarm:(SFAlarmSound)alarm {
    pthread_mutex_lock(&_lock);
    if (alarm != _alarm) { _alarm = alarm; _alarmPos = 0; }
    pthread_mutex_unlock(&_lock);
    if (alarm != SFAlarmSoundNone) [self wake];
}

- (void)setPumpRunning:(BOOL)running pressure:(double)mmHg {
    pthread_mutex_lock(&_lock);
    _pump = running; _pumpPressure = mmHg;
    pthread_mutex_unlock(&_lock);
    if (running) [self wake];
}

- (void)valveStep {
    Voice v = {0};
    v.kind = VNoise; v.amp = 0.30 * _gain[SFVolMonitor]; v.len = (long)(0.20 * SR);
    v.attack = 0.003 * SR; v.release = 0.04 * SR; v.decayTau = 0.07 * SR; v.click = YES;
    [self addVoice:v];
}

- (void)valveDump {
    Voice v = {0};
    v.kind = VNoise; v.amp = 0.40 * _gain[SFVolMonitor]; v.len = (long)(1.5 * SR);
    v.attack = 0.01 * SR; v.release = 0.2 * SR; v.decayTau = 0.55 * SR; v.click = YES;
    [self addVoice:v];
}

- (void)setDefibTone:(NSInteger)mode progress:(double)progress {
    pthread_mutex_lock(&_lock);
    if (mode != _dTone) _dPos = 0;
    _dTone = mode; _dProg = MAX(0, MIN(1, progress));
    pthread_mutex_unlock(&_lock);
    if (mode != 0) [self wake];
}

// ANDROID (guscio 25/11): «cia-clack» dei relè (uno scatto secco e chiaro, subito dopo quello più forte e pieno) con il tonfo
- (void)scatto:(double)amp sec:(double)sec tau:(double)tau {
    Voice v = {0};
    v.kind = VNoise; v.amp = amp * _gain[SFVolMonitor]; v.len = (long)(sec * SR);
    v.attack = 0.0005 * SR; v.release = 0.02 * SR; v.decayTau = tau * SR; v.click = YES;
    [self addVoice:v];
}
- (void)colpo:(double)hz amp:(double)amp sec:(double)sec {
    Voice t = {0};
    t.kind = VTone; t.freq = hz; t.amp = amp * _gain[SFVolMonitor]; t.len = (long)(sec * SR); t.attack = 0.001 * SR; t.release = sec * 0.7 * SR;
    [self addVoice:t];
}
- (void)shockSound {
    [self scatto:0.55 sec:0.07 tau:0.012]; [self colpo:2100 amp:0.16 sec:0.03];                         // «cia»
    __weak SoundEngine *me = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.085 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [me scatto:0.95 sec:0.30 tau:0.045]; [me colpo:180 amp:0.45 sec:0.09]; [me colpo:70 amp:0.6 sec:0.26];   // «clack» + tonfo
    });
}

- (void)metronomeTick {
    Voice v = {0};
    v.kind = VTone; v.freq = 1250; v.amp = 0.38 * _gain[SFVolMonitor]; v.len = (long)(0.06 * SR); v.attack = 0.001 * SR; v.release = 0.025 * SR;   // "tic" ben udibile sopra la voce
    [self addVoice:v];
}

// ANDROID (guasti 22/11): «cip» del dispositivo SPENTO con un malfunzionamento (diverso dal bip del battito e dal metronomo)
- (void)faultChirp {
    Voice v = {0};
    v.kind = VTone; v.freq = 2900; v.amp = 0.30 * _gain[SFVolMonitor]; v.len = (long)(0.07 * SR); v.attack = 0.002 * SR; v.release = 0.03 * SR;
    [self addVoice:v];
}
// ANDROID (suoni 25/11): trasmissione dell'ECG, risposta della centrale, errore
- (void)blip:(double)hz sec:(double)sec amp:(double)amp {
    Voice v = {0};
    v.kind = VTone; v.freq = hz; v.amp = amp * _gain[SFVolMonitor]; v.len = (long)(sec * SR); v.attack = 0.003 * SR; v.release = 0.03 * SR;
    [self addVoice:v];
}
- (void)blip:(double)hz sec:(double)sec amp:(double)amp after:(double)delay {
    if (delay <= 0) { [self blip:hz sec:sec amp:amp]; return; }
    __weak SoundEngine *me = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [me blip:hz sec:sec amp:amp]; });
}
- (void)txProgress { [self blip:1400 sec:0.07 amp:0.22]; [self blip:1900 sec:0.07 amp:0.22 after:0.11]; }
- (void)txDone { [self blip:880 sec:0.12 amp:0.34]; [self blip:1175 sec:0.12 amp:0.34 after:0.14]; [self blip:1568 sec:0.22 amp:0.36 after:0.28]; }
- (void)rxChime { for (int k = 0; k < 2; k++) { [self blip:1320 sec:0.22 amp:0.5 after:0.75 * k]; [self blip:990 sec:0.34 amp:0.5 after:0.75 * k + 0.26]; } }
- (void)errorBuzz { for (int k = 0; k < 2; k++) { [self blip:196 sec:0.16 amp:0.5 after:0.22 * k]; [self blip:294 sec:0.16 amp:0.3 after:0.22 * k]; } }

#pragma mark - Sintesi (thread audio)

static inline double noise(unsigned int *s) {
    *s = *s * 1664525u + 1013904223u;
    return ((*s >> 9) / (double)(1u << 23)) * 2.0 - 1.0;
}

// Melodie d'allarme: dal profilo sonoro del layout (SFAlarmProfiles: impulsi, timbro, periodo di ripetizione)

- (void)render:(int16_t *)out frames:(UInt32)n {
    pthread_mutex_lock(&_lock);
    double master = _master;
    BOOL audible = NO;
    for (UInt32 i = 0; i < n; i++) {
        double s = 0;
        // voci (bip e valvola)
        for (int k = 0; k < MAXVOICE; k++) {
            Voice *v = &_voices[k];
            if (v->kind == 0) continue;
            double env = 1.0;
            if (v->pos < v->attack) env = v->pos / v->attack;
            long left = v->len - v->pos;
            if (left < v->release) env *= MAX(0.0, left / v->release);
            if (v->kind == VTone) {
                s += v->amp * env * (v->harm2 || v->harm3
                     ? (sin(v->phase) + v->harm2 * sin(2 * v->phase) + v->harm3 * sin(3 * v->phase)) / (1 + v->harm2 + v->harm3)
                     : sin(v->phase));
                v->phase += 2 * M_PI * v->freq / SR;
            } else {
                // sibilo dell'aria: rumore filtrato passa-alto (lp sottratto) con decadimento
                double w = noise(&_rng);
                v->lp += 0.25 * (w - v->lp);
                double hiss = (w - v->lp) * exp(-v->pos / v->decayTau);
                if (v->click && v->pos < 0.004 * SR) hiss += 0.8 * (1.0 - v->pos / (0.004 * SR)) * (v->pos % 2 ? 1 : -1);
                s += v->amp * env * hiss;
            }
            if (++v->pos >= v->len) v->kind = 0;
        }
        // pompa: ronzio del motorino (dente di sega ~100-130 Hz) + rumore meccanico
        double target = _pump ? 1.0 : 0.0;
        _pumpEnv += (target - _pumpEnv) * 0.0015;
        if (_pumpEnv > 0.0005) {
            double f0 = 95.0 + _pumpPressure * 0.18;            // il timbro sale con la pressione
            _pumpPhase += f0 / SR; if (_pumpPhase >= 1) _pumpPhase -= 1;
            double saw = 2 * _pumpPhase - 1;
            double rattle = noise(&_rng) * (0.5 + 0.5 * sin(2 * M_PI * _pumpPhase));
            _pumpLP += 0.18 * ((0.55 * saw + 0.45 * rattle) - _pumpLP);
            s += 0.33 * _gain[SFVolMonitor] * _pumpEnv * _pumpLP * (0.9 + 0.1 * sin(2 * M_PI * 7 * i / SR));
        }
        // defibrillatore: carica = sibilo che sale; pronto = bip ripetuti a 1 kHz
        double dTarget = _dTone ? 1.0 : 0.0;
        _dEnv += (dTarget - _dEnv) * 0.004;
        if (_dEnv > 0.0005) {
            double f = _dTone == 1 ? 420.0 + 900.0 * _dProg : 1000.0;
            _dPhase += 2 * M_PI * f / SR; if (_dPhase > 2 * M_PI) _dPhase -= 2 * M_PI;
            double gate = 1.0;
            if (_dTone == 2) { double ph = fmod(_dPos / SR, 0.5); gate = ph < 0.25 ? MIN(1.0, MIN(ph, 0.25 - ph) / 0.01) : 0; }
            s += 0.20 * _gain[SFVolMonitor] * _dEnv * gate * (sin(_dPhase) + 0.2 * sin(2 * _dPhase));
            _dPos++;
        }
        // allarme
        if (_alarm != SFAlarmSoundNone) { s += _gain[SFVolAlarm] * _prof.gain * SFProfileAlarmSample(&_prof, (int)_alarm, _alarmPos / SR); _alarmPos++; }

        s *= master;
        if (s > 1) s = 1; if (s < -1) s = -1;
        out[i] = (int16_t)(s * 30000);
        if (out[i]) audible = YES;
    }
    pthread_mutex_unlock(&_lock);
    if (audible || _pump || _dTone || _alarm != SFAlarmSoundNone) _lastAudible = CACurrentMediaTime();
}

static void SFCallback(void *user, AudioQueueRef q, AudioQueueBufferRef buf) {
    SoundEngine *e = (__bridge SoundEngine *)user;
    [e render:(int16_t *)buf->mAudioData frames:FRAMES];
    buf->mAudioDataByteSize = FRAMES * 2;
    AudioQueueEnqueueBuffer(q, buf, 0, NULL);
}

@end
