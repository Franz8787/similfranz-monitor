// similFranz Controller — «Sala» in diretta (portato da CtlSala.kt, 04/12/2026).
// Immagine della fotocamera frontale del monitor (MJPEG, GET /api/v1/live/video) e audio del suo microfono
// (PCM 16 bit mono 16 kHz little-endian, GET /api/v1/live/audio). SOLO DIRETTA: niente registrato, niente su disco
// (in memoria solo l'ultimo fotogramma e al massimo ~0,4 s di audio).
//
// TRASPORTO (limite dell'iPad): il collegamento con il monitor è Multipeer (SFLink), fatto di messaggi JSON
// richiesta→risposta: un flusso continuo non ci passa. Per ogni flusso la Sala prova, in quest'ordine:
//  1. collegamento diretto con un flusso Multipeer (SFLink openStream: richiesta con "stream", il monitor apre
//     startStreamWithName). Funziona anche senza rete, ma solo se il monitor lo sa fare: il monitor iPad del 04/12 risponde
//     409 «live_wifi_only» (INVENTARIO_porting/SALA_IPAD.md §5) e allora non lo si riprova fino al collegamento successivo;
//  2. HTTP via Wi-Fi verso il monitor (porta 8080 di serie): richiede i due iPad sulla STESSA rete Wi-Fi e che il monitor
//     dica il suo indirizzo (discoveryInfo Multipeer "ip"/"port", oppure nello stato "net": {"ip","port"} o "ip"/"wifi_ip";
//     per le prove: preferenza sf_monitor_ip). Senza rete comune la Sala non c'è e il pannello lo dice.
// Prestazioni (A5): ogni flusso legge su un thread/coda propri a priorità bassa; il JPEG si decodifica lì e si mostra solo
// l'ultimo fotogramma (se il main thread non ha ancora mostrato il precedente, il nuovo si salta); i comandi della regia
// (SFLink, main thread) non aspettano mai la Sala. L'audio resta acceso anche chiudendo il pannello; il video no (regia).
#import "CtlSala.h"
#import "CtlModel.h"
#import "SFLink.h"
#import "SFLog.h"
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>
#include <string.h>
#include <arpa/inet.h>
#include <netinet/in.h>

static const double kRate = 16000.0;
static const NSUInteger kMaxQueueBytes = 12800;      // 0,4 s: oltre si salta avanti (ritardo basso)
static const NSUInteger kKeepBytes = 4800;           // dopo il salto restano 0,15 s
static const NSUInteger kStartBytes = 3200;          // si comincia a suonare con 0,1 s in coda
static const UInt32 kAQBufBytes = 1280;              // 40 ms per buffer
static const int kAQBuffers = 3;

static void Main(dispatch_block_t b) { dispatch_async(dispatch_get_main_queue(), b); }

#pragma mark - Condotto: una connessione che consegna byte (Multipeer o HTTP)

// onData gira sul thread/coda di lettura (priorità bassa); onEnd sul main thread:
// status 200 = flusso finito dopo essere partito; altrimenti status della risposta (0 = rete), body/err leggibili
@interface CtlSalaPipe : NSObject <NSURLSessionDataDelegate>
@property (nonatomic, copy) void (^onData)(NSData *d);
@property (nonatomic, copy) void (^onStart)(void);
@property (nonatomic, copy) void (^onEnd)(NSInteger status, NSDictionary *body, NSString *netError);
- (void)startWithStream:(NSInputStream *)s;
- (void)startWithURL:(NSURL *)url headers:(NSDictionary *)h;
- (void)cancel;
@end

@implementation CtlSalaPipe {
    volatile BOOL _cancelled; BOOL _ended;
    NSURLSession *_session; NSInteger _status; NSMutableData *_errBody;
    // NSURLSession apre da sé multipart/x-mixed-replace: una risposta per parte (image/jpeg) e solo il corpo nei dati.
    // Qui si ricompone la parte con la sua intestazione, così il lettore del video resta uno solo (diretto o Wi-Fi).
    BOOL _started, _partMode; NSMutableData *_part; NSString *_partHead; long long _partLen;
}
- (void)flushPart {
    if (!_part.length) return;
    NSMutableData *d = [NSMutableData dataWithData:[[NSString stringWithFormat:@"--sfframe\r\nContent-Length: %lu\r\n%@\r\n", (unsigned long)_part.length, _partHead ?: @""]
                                                    dataUsingEncoding:NSISOLatin1StringEncoding]];
    [d appendData:_part]; [d appendBytes:"\r\n" length:2];
    _part = [NSMutableData data];
    if (self.onData) self.onData(d);
}
- (void)end:(NSInteger)status body:(NSDictionary *)b err:(NSString *)e {
    Main(^{ if (self->_ended) return; self->_ended = YES; if (!self->_cancelled && self.onEnd) self.onEnd(status, b, e); });
}
- (void)startWithStream:(NSInputStream *)s {
    if (self.onStart) self.onStart();
    NSThread *t = [[NSThread alloc] initWithTarget:self selector:@selector(readLoop:) object:s];
    t.name = @"it.simulafranz.sala.diretto"; t.threadPriority = 0.2;
    [t start];
}
- (void)readLoop:(NSInputStream *)s {
    @autoreleasepool { [s open]; }
    uint8_t *buf = malloc(32768);
    while (!_cancelled) {
        @autoreleasepool {
            NSStreamStatus st = s.streamStatus;
            if (st == NSStreamStatusAtEnd || st == NSStreamStatusError || st == NSStreamStatusClosed) break;
            if (!s.hasBytesAvailable) { usleep(5000); continue; }
            NSInteger n = [s read:buf maxLength:32768];
            if (n < 0) break;
            if (n > 0 && self.onData) self.onData([NSData dataWithBytes:buf length:(NSUInteger)n]);
        }
    }
    free(buf);
    [s close];
    [self end:200 body:nil err:nil];
}
- (void)startWithURL:(NSURL *)url headers:(NSDictionary *)h {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    c.timeoutIntervalForRequest = 8;         // silenzio massimo fra due pezzi del flusso
    c.timeoutIntervalForResource = 3600;
    c.URLCache = nil; c.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    NSOperationQueue *q = [NSOperationQueue new]; q.maxConcurrentOperationCount = 1; q.qualityOfService = NSQualityOfServiceUtility;
    _session = [NSURLSession sessionWithConfiguration:c delegate:self delegateQueue:q];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    [h enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) { [r setValue:[v description] forHTTPHeaderField:k]; }];
    [[_session dataTaskWithRequest:r] resume];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    NSHTTPURLResponse *hr = [response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)response : nil;
    NSInteger st = hr ? hr.statusCode : (_started ? 200 : 0);
    if (_started && st == 200) {                                  // parte successiva del flusso multipart
        [self flushPart];
    } else {
        _status = st;
        if (_status == 200) { _started = YES; Main(^{ if (!self->_cancelled && self.onStart) self.onStart(); }); }
        else _errBody = [NSMutableData data];
    }
    if (_status == 200 && [response.MIMEType hasPrefix:@"image/"]) {
        _partMode = YES; _part = [NSMutableData data]; _partLen = response.expectedContentLength;
        NSMutableString *h = [NSMutableString string];
        [hr.allHeaderFields enumerateKeysAndObjectsUsingBlock:^(NSString *k, id v, BOOL *stop) {
            NSString *l = [k lowercaseString];
            if ([l isEqualToString:@"x-sf-t"] || [l isEqualToString:@"x-sf-rot"]) [h appendFormat:@"%@: %@\r\n", l, v];
        }];
        _partHead = h;
    }
    completionHandler(NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    if (_cancelled) return;
    if (_status == 200 && _partMode) { [_part appendData:data]; if (_partLen > 0 && (long long)_part.length >= _partLen) [self flushPart]; }
    else if (_status == 200) { if (self.onData) self.onData(data); }
    else if (_errBody.length < 8192) [_errBody appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (!error && _partMode) [self flushPart];
    NSDictionary *b = _errBody.length ? [NSJSONSerialization JSONObjectWithData:_errBody options:0 error:NULL] : nil;
    [self end:_status ?: 0 body:[b isKindOfClass:[NSDictionary class]] ? b : nil err:error.localizedDescription];
    [session finishTasksAndInvalidate];
}
- (void)cancel {
    _cancelled = YES;
    [_session invalidateAndCancel]; _session = nil;
}
@end

#pragma mark - Indirizzo Wi-Fi del monitor (Bonjour)

// Il monitor iPad (0.15) non dice il suo indirizzo sul collegamento diretto ma pubblica sulla Wi-Fi il servizio Bonjour
// «_similfranz-http._tcp.» (nome = nome del monitor, TXT "id" = deviceId, lo stesso della discoveryInfo Multipeer).
// Lo si cerca per qualche secondo; se non c'è, i due iPad non sono sulla stessa rete Wi-Fi.
@interface CtlSalaFinder : NSObject <NSNetServiceBrowserDelegate, NSNetServiceDelegate>
- (void)findId:(NSString *)monId name:(NSString *)name timeout:(double)t done:(void (^)(NSString *ip, NSInteger port))done;
- (void)cancel;
@end

@implementation CtlSalaFinder {
    NSNetServiceBrowser *_browser; NSMutableArray<NSNetService *> *_found;
    NSString *_id, *_name; void (^_done)(NSString *, NSInteger);
}
- (void)findId:(NSString *)monId name:(NSString *)name timeout:(double)t done:(void (^)(NSString *, NSInteger))done {
    [self cancel];
    _id = [monId copy]; _name = [name copy]; _done = [done copy]; _found = [NSMutableArray array];
    _browser = [NSNetServiceBrowser new]; _browser.delegate = self;
    [_browser searchForServicesOfType:@"_similfranz-http._tcp." inDomain:@"local."];
    __weak CtlSalaFinder *me = self; void (^mine)(NSString *, NSInteger) = _done;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(t * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CtlSalaFinder *f = me; if (f && f->_done == mine) [f finish:nil port:0];
    });
}
- (void)finish:(NSString *)ip port:(NSInteger)port {
    void (^d)(NSString *, NSInteger) = _done; _done = nil;
    [self cancel];
    if (d) d(ip, port);
}
- (void)cancel {
    [_browser stop]; _browser.delegate = nil; _browser = nil;
    for (NSNetService *s in _found) { [s stop]; s.delegate = nil; }
    [_found removeAllObjects];
}
- (void)netServiceBrowser:(NSNetServiceBrowser *)b didFindService:(NSNetService *)s moreComing:(BOOL)more {
    if (!_done) return;
    SFLog(@"sala: Bonjour trovato \"%@\"", s.name);
    [_found addObject:s]; s.delegate = self; [s resolveWithTimeout:4];
}
- (void)netServiceDidResolveAddress:(NSNetService *)s {
    if (!_done) return;
    NSDictionary *txt = s.TXTRecordData ? [NSNetService dictionaryFromTXTRecordData:s.TXTRecordData] : nil;
    NSString *sid = txt[@"id"] ? [[NSString alloc] initWithData:txt[@"id"] encoding:NSUTF8StringEncoding] : nil;
    BOOL match = (_id.length && [sid isEqualToString:_id]) || (_name.length && [s.name isEqualToString:_name]);
    if (!match) { SFLog(@"sala: Bonjour \"%@\" (id %@) non è il monitor collegato (%@ / %@)", s.name, sid, _name, _id); return; }
    for (NSData *a in s.addresses) {
        if (a.length < sizeof(struct sockaddr_in)) continue;
        const struct sockaddr_in *sin = a.bytes;
        if (sin->sin_family != AF_INET) continue;
        char buf[INET_ADDRSTRLEN];
        if (!inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof buf)) continue;
        [self finish:[NSString stringWithUTF8String:buf] port:s.port > 0 ? s.port : 8080];
        return;
    }
}
- (void)netServiceBrowserWillSearch:(NSNetServiceBrowser *)b { SFLog(@"sala: ricerca Bonjour avviata"); }
- (void)netService:(NSNetService *)s didNotResolve:(NSDictionary *)err { SFLog(@"sala: Bonjour \"%@\" non risolto %@", s.name, err); }
- (void)netServiceBrowser:(NSNetServiceBrowser *)b didNotSearch:(NSDictionary *)err { SFLog(@"sala: ricerca Bonjour non avviata %@", err); }
@end

#pragma mark - Sala

@implementation CtlSala {
    __weak CtlModel *_m;
    NSInteger _vGen, _aGen, _vTries, _aTries, _linkGen;
    CtlSalaPipe *_vPipe, *_aPipe;
    BOOL _mpNoStream; NSInteger _mpNoStreamGen;     // il monitor non manda flussi sul diretto (fino al collegamento successivo)
    CtlSalaFinder *_finder; NSString *_bjIP; NSInteger _bjPort, _bjGen;   // indirizzo trovato con Bonjour (per sessione)
    BOOL _inChange, _changeAgain;
    NSTimer *_watch; NSInteger _watchGen;
    // video (thread di lettura)
    volatile BOOL _framePosted; long long _minDelta;
    double _winStart; int _winFrames; long long _winBytes;
    // audio
    AudioQueueRef _aq; BOOL _aqRunning; NSLock *_aLock; NSMutableData *_ring; long long _aWinBytes; double _aWinStart;
    double _lastAudioLog;
}

- (instancetype)initWithModel:(CtlModel *)m {
    if ((self = [super init])) { _m = m; _volume = 0.8; _aLock = [NSLock new]; _ring = [NSMutableData data]; _delayMs = -1; }
    return self;
}
- (void)dealloc { [self stopAll]; }
// mai rientrante: chi ascolta (il pannello) può a sua volta comandare la Sala; il giro dopo parte dal main loop
- (void)changed {
    if (_inChange) { if (!_changeAgain) { _changeAgain = YES; Main(^{ self->_changeAgain = NO; [self changed]; }); } return; }
    _inChange = YES;
    if (self.onChange) self.onChange();
    _inChange = NO;
}
- (void)changedAsync { Main(^{ [self changed]; }); }

#pragma mark Comandi (main thread)

- (void)startVideo {
    if (_videoOn) return;
    _videoOn = YES; _videoError = nil; _vGen++; _videoWaiting = YES; _vTries = 0;
    NSInteger g = _vGen;            // l'apertura parte dal main loop: un errore immediato non rientra in chi ha chiamato
    Main(^{ if ([self live:YES gen:g]) [self openVideo:g]; });
    [self ensureWatch]; [self changed];
}
- (void)stopVideo {
    if (!_videoOn) return;
    _videoOn = NO; _vGen++;
    [_vPipe cancel]; _vPipe = nil;
    _fps = 0; _kbps = 0; _delayMs = -1;
    [self stopWatchIfIdle]; [self changed];
}
- (void)restartVideo { if (_videoOn) { [self stopVideo]; [self startVideo]; } }
// l'errore del video resta finché l'istruttore non chiede di riprovare (aprendo la Sala, «Riprova», «Qualità»)
- (void)retryVideo { if (!_videoOn) _videoError = nil; }
- (void)setAudio:(BOOL)on {
    if (on == _audioOn) return;
    _audioOn = on; _aGen++;
    if (on) { _audioError = nil; _audioWaiting = YES; _aTries = 0; NSInteger g = _aGen; Main(^{ if ([self live:NO gen:g]) [self openAudio:g]; }); [self ensureWatch]; }
    else { [_aPipe cancel]; _aPipe = nil; [self stopQueue]; _audioKbps = 0; _audioLevel = 0; _audioBufMs = 0; [self stopWatchIfIdle]; }
    [self changed];
}
- (void)setVolume:(double)v {
    _volume = MAX(0, MIN(1, v));
    if (_aq) AudioQueueSetParameter(_aq, kAudioQueueParam_Volume, (AudioQueueParameterValue)_volume);
}
- (void)stopAll { [self stopVideo]; [self setAudio:NO]; if (!_videoOn && !_audioOn) { [_finder cancel]; _finder = nil; } }

// il collegamento cade (o cambia sessione): tutto si chiude da solo
- (void)ensureWatch {
    if (_watch) return;
    _watchGen = _m.link.sessionGen;
    _watch = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(watchTick) userInfo:nil repeats:YES];
}
- (void)watchTick {
    CtlModel *m = _m;
    if ((_videoOn || _audioOn) && (!m || m.link.state != SFLinkConnected || m.link.sessionGen != _watchGen)) {
        SFLog(@"sala: collegamento caduto, video e audio chiusi");
        [self stopAll];
        if (self.onClosed) self.onClosed(@"Sala chiusa: il collegamento con il monitor è caduto");
    }
}
- (void)stopWatchIfIdle { if (!_videoOn && !_audioOn) { [_watch invalidate]; _watch = nil; } }

#pragma mark Apertura di un flusso (diretto, poi Wi-Fi)

static NSString *ErrorText(NSInteger st, NSDictionary *b, NSString *net) {
    NSString *msg = [b[@"message"] isKindOfClass:[NSString class]] ? b[@"message"] : nil;
    if (st == 423) return @"Sala non disponibile: comanda un altro controller";
    if (st == 401) return @"Sala non disponibile: PIN non valido";
    if (st == 404) return @"Questo monitor non ha ancora la «Sala»: aggiorna similFranz Monitor";
    if (st == 429) return msg ?: @"Sala già aperta su due finestre: chiudine una";
    if (msg) return msg;
    if (st == 0) return net ? @"Sala non raggiungibile via Wi-Fi: i due iPad devono essere sulla stessa rete Wi-Fi" : @"Sala chiusa: il monitor non risponde";
    return [NSString stringWithFormat:@"Sala non disponibile (errore %ld)", (long)st];
}

// indirizzo Wi-Fi del monitor: quello che dice (stato o discoveryInfo, per le prove sf_monitor_ip), altrimenti Bonjour
- (void)wifiURL:(NSString *)path done:(void (^)(NSURL *u))done {
    CtlModel *m = _m;
    NSDictionary *info = m.link.connectedInfo, *st = m.state;
    NSDictionary *net = [st[@"net"] isKindOfClass:[NSDictionary class]] ? st[@"net"] : nil;
    NSString *ip = nil; id port = nil;
    for (id c in @[net[@"ip"] ?: [NSNull null], st[@"ip"] ?: [NSNull null], st[@"wifi_ip"] ?: [NSNull null], info[@"ip"] ?: [NSNull null],
                   [[NSUserDefaults standardUserDefaults] stringForKey:@"sf_monitor_ip"] ?: [NSNull null]])
        if ([c isKindOfClass:[NSString class]] && [c length]) { ip = c; break; }
    for (id c in @[net[@"port"] ?: [NSNull null], st[@"port"] ?: [NSNull null], info[@"port"] ?: [NSNull null]])
        if ([c respondsToSelector:@selector(integerValue)] && [c integerValue] > 0) { port = c; break; }
    if (ip) { done([NSURL URLWithString:[NSString stringWithFormat:@"http://%@:%ld%@", ip, (long)(port ? [port integerValue] : 8080), path]]); return; }
    NSInteger gen = m.link.sessionGen;
    if (_bjIP && _bjGen == gen) { done([NSURL URLWithString:[NSString stringWithFormat:@"http://%@:%ld%@", _bjIP, (long)_bjPort, path]]); return; }
    if (!_finder) _finder = [CtlSalaFinder new];
    __weak CtlSala *me = self;
    [_finder findId:info[@"id"] name:m.link.connectedName timeout:5 done:^(NSString *fip, NSInteger fport) {
        CtlSala *s = me; if (!s) return;
        if (fip) { s->_bjIP = fip; s->_bjPort = fport; s->_bjGen = gen; SFLog(@"sala: monitor trovato sulla Wi-Fi (Bonjour) %@:%ld", fip, (long)fport); }
        else SFLog(@"sala: monitor non trovato sulla Wi-Fi (Bonjour)");
        done(fip ? [NSURL URLWithString:[NSString stringWithFormat:@"http://%@:%ld%@", fip, (long)fport, path]] : nil);
    }];
}

- (void)open:(NSString *)path video:(BOOL)video gen:(NSInteger)g {
    CtlModel *m = _m;
    if (!m || m.stage != CtlStageReady) { [self failed:video gen:g status:0 body:nil net:nil]; return; }
    if (_mpNoStream && _mpNoStreamGen != m.link.sessionGen) _mpNoStream = NO;
    __weak CtlSala *me = self;
    void (^viaWifi)(void) = ^{
        CtlSala *s = me; if (!s || ![s live:video gen:g]) return;
        [s wifiURL:path done:^(NSURL *u) {
            CtlSala *s2 = me; if (!s2 || ![s2 live:video gen:g]) return;
            if (!u) { [s2 fatal:video gen:g text:@"La Sala passa solo dalla Wi-Fi: collega il monitor e questo iPad alla stessa rete Wi-Fi"]; return; }
            SFLog(@"sala: %@ via Wi-Fi %@", video ? @"video" : @"audio", u.host);
            CtlSalaPipe *p = [s2 makePipe:video gen:g];
            [p startWithURL:u headers:[m liveHeaders]];
        }];
    };
    if (_mpNoStream) { viaWifi(); return; }
    [m.link openStream:path headers:[m liveHeaders] completion:^(NSInputStream *stream, NSInteger status, NSDictionary *b) {
        CtlSala *s = me; if (!s) { [stream close]; return; }
        if (![s live:video gen:g]) { [stream close]; return; }
        if (stream) { SFLog(@"sala: %@ sul collegamento diretto", video ? @"video" : @"audio"); [[s makePipe:video gen:g] startWithStream:stream]; return; }
        BOOL wifiOnly = status == 409 && [b[@"error"] isEqual:@"live_wifi_only"];
        if (status == 0 || wifiOnly || (status == 200 && !b[@"stream"])) {       // il diretto non porta flussi: Wi-Fi
            s->_mpNoStream = YES; s->_mpNoStreamGen = m.link.sessionGen;
            viaWifi(); return;
        }
        [s failed:video gen:g status:status body:b net:nil];
    }];
}
- (BOOL)live:(BOOL)video gen:(NSInteger)g { return video ? (_videoOn && g == _vGen) : (_audioOn && g == _aGen); }

- (CtlSalaPipe *)makePipe:(BOOL)video gen:(NSInteger)g {
    CtlSalaPipe *p = [CtlSalaPipe new];
    __weak CtlSala *me = self; __weak CtlSalaPipe *wp = p;
    if (video) {
        [_vPipe cancel]; _vPipe = p;
        _minDelta = LLONG_MAX; _winStart = CACurrentMediaTime(); _winFrames = 0; _winBytes = 0;
        NSMutableData *buf = [NSMutableData data];          // un buffer per condotto: mai condiviso fra due thread di lettura
        p.onData = ^(NSData *d) { [me videoData:d buf:buf gen:g]; };
    } else {
        [_aPipe cancel]; _aPipe = p;
        _aWinStart = CACurrentMediaTime(); _aWinBytes = 0;
        p.onData = ^(NSData *d) { [me audioData:d gen:g]; };
    }
    p.onStart = ^{
        CtlSala *s = me; if (!s || ![s live:video gen:g]) return;
        if (video) { s->_vTries = 0; s->_videoError = nil; SFLog(@"sala: video in arrivo"); }
        else { s->_aTries = 0; s->_audioError = nil; SFLog(@"sala: audio in arrivo"); }
        [s changed];
    };
    p.onEnd = ^(NSInteger status, NSDictionary *b, NSString *net) {
        CtlSala *s = me; if (!s || ![s live:video gen:g]) return;
        if (video ? s->_vPipe != wp : s->_aPipe != wp) return;
        if (status == 200) {          // scaduto (10 min) o interrotto: si riapre da solo
            if (video) s->_videoWaiting = YES; else { s->_audioWaiting = YES; [s stopQueue]; }
            [s changed];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if ([s live:video gen:g]) [s open:video ? [s videoPath] : @"/api/v1/live/audio" video:video gen:g]; });
            return;
        }
        [s failed:video gen:g status:status body:b net:net];
    };
    return p;
}
- (NSString *)videoPath { return self.lowQuality ? @"/api/v1/live/video?size=320" : @"/api/v1/live/video"; }
- (void)openVideo:(NSInteger)g { [self open:[self videoPath] video:YES gen:g]; }
- (void)openAudio:(NSInteger)g { [self open:@"/api/v1/live/audio" video:NO gen:g]; }

// risposta d'errore o rete: 403 (permesso in attesa sul monitor) riprova fino a 10 volte ogni 2 s; nessuna risposta 3 volte
- (void)failed:(BOOL)video gen:(NSInteger)g status:(NSInteger)st body:(NSDictionary *)b net:(NSString *)net {
    if (![self live:video gen:g]) return;
    if (st == 0 && net) _bjIP = nil;          // l'indirizzo trovato non risponde più: al prossimo giro si ricerca
    NSString *e = ErrorText(st, b, net);
    SFLog(@"sala: %@ rifiutato (%ld): %@%@", video ? @"video" : @"audio", (long)st, e, net ? [@" · " stringByAppendingString:net] : @"");
    NSInteger tries = video ? ++_vTries : ++_aTries;
    if ((st == 403 && tries <= 10) || (st == 0 && !net && tries <= 3)) {
        if (video) _videoError = e; else _audioError = e;
        [self changed];
        __weak CtlSala *me = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((st == 403 ? 2.0 : 1.0) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            CtlSala *s = me; if (s && [s live:video gen:g]) [s open:video ? [s videoPath] : @"/api/v1/live/audio" video:video gen:g]; });
        return;
    }
    [self fatal:video gen:g text:e];
}
- (void)fatal:(BOOL)video gen:(NSInteger)g text:(NSString *)e {
    if (![self live:video gen:g]) return;
    // l'errore va scritto PRIMA di fermare: chi ascolta (il pannello) riapre il video solo se non c'è un errore.
    // (Prima: stop -> changed -> il pannello vedeva «spento, nessun errore» -> startVideo -> fatal -> … all'infinito.)
    if (video) { _videoError = e; [self stopVideo]; _videoError = e; } else { _audioError = e; [self setAudio:NO]; _audioError = e; }
    if (self.onClosed) self.onClosed(e);
    [self changed];
}

#pragma mark Video (thread di lettura, priorità bassa)

static NSInteger Find(NSData *d, NSUInteger from, const char *pat, size_t n) {
    if (d.length < from + n) return -1;
    const void *p = memmem((const char *)d.bytes + from, d.length - from, pat, n);
    return p ? (NSInteger)((const char *)p - (const char *)d.bytes) : -1;
}

- (void)videoData:(NSData *)d buf:(NSMutableData *)_vBuf gen:(NSInteger)g {
    if (g != _vGen) return;
    [_vBuf appendData:d];
    while (g == _vGen) {
        // intestazione della parte: «--sfframe\r\n…\r\n\r\n»
        NSInteger start = Find(_vBuf, 0, "--", 2);
        if (start < 0) { if (_vBuf.length > 4) [_vBuf replaceBytesInRange:NSMakeRange(0, _vBuf.length - 1) withBytes:NULL length:0]; return; }
        NSInteger hend = Find(_vBuf, (NSUInteger)start, "\r\n\r\n", 4);
        if (hend < 0) { if (_vBuf.length - start > 1024) [_vBuf setLength:0]; return; }
        NSString *head = [[NSString alloc] initWithBytes:(const char *)_vBuf.bytes + start length:(NSUInteger)(hend - start) encoding:NSISOLatin1StringEncoding];
        long len = -1; long long t = 0; int rot = 0;
        for (NSString *line in [head componentsSeparatedByString:@"\r\n"]) {
            NSRange r = [line rangeOfString:@":"]; if (r.location == NSNotFound) continue;
            NSString *k = [[line substringToIndex:r.location] lowercaseString], *v = [[line substringFromIndex:r.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if ([k isEqualToString:@"content-length"]) len = (long)[v longLongValue];
            else if ([k isEqualToString:@"x-sf-t"]) t = [v longLongValue];
            else if ([k isEqualToString:@"x-sf-rot"]) rot = [v intValue];
        }
        NSUInteger body = (NSUInteger)hend + 4;
        if (len <= 0 || len > 2000000) { [_vBuf replaceBytesInRange:NSMakeRange(0, body) withBytes:NULL length:0]; continue; }
        if (_vBuf.length < body + (NSUInteger)len) return;            // il fotogramma non è ancora tutto arrivato
        NSData *jpeg = [_vBuf subdataWithRange:NSMakeRange(body, (NSUInteger)len)];
        [_vBuf replaceBytesInRange:NSMakeRange(0, body + (NSUInteger)len) withBytes:NULL length:0];
        [self frame:jpeg t:t rot:rot gen:g];
    }
}

- (void)frame:(NSData *)jpeg t:(long long)t rot:(int)rot gen:(NSInteger)g {
    long long now = (long long)([[NSDate date] timeIntervalSince1970] * 1000);
    // ritardo: il minimo di (arrivo − partenza) vale come «quasi zero» (orologi diversi); sopra il minimo = ritardo
    if (t > 0) { long long dd = now - t; if (dd < _minDelta) _minDelta = dd; _delayMs = (dd - _minDelta) + 30; }
    _framesGot++; _winFrames++; _winBytes += (long long)jpeg.length;
    double el = CACurrentMediaTime() - _winStart;
    if (el >= 1.0) {
        _fps = _winFrames / el; _kbps = _winBytes / 1024.0 / el; _winFrames = 0; _winBytes = 0; _winStart = CACurrentMediaTime();
        if (_framesGot % 40 < 9) SFLog(@"sala: video %.1f fps, %.0f kB/s, ritardo %lld ms, %lld fotogrammi", _fps, _kbps, _delayMs, _framesGot);
        [self changedAsync];
    }
    if (_framePosted) return;                     // il main thread è indietro: si salta (niente coda)
    UIImage *img = [UIImage imageWithData:jpeg];
    if (!img.CGImage) return;
    // decodifica QUI (non nel main thread al primo disegno): si ridisegna in una bitmap, ruotata se serve
    size_t w = CGImageGetWidth(img.CGImage), h = CGImageGetHeight(img.CGImage);
    BOOL swap = (rot % 180) != 0;
    size_t W = swap ? h : w, H = swap ? w : h;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, W, H, 8, 0, cs, kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(cs);
    if (!c) return;
    if (rot % 360) { CGContextTranslateCTM(c, W / 2.0, H / 2.0); CGContextRotateCTM(c, -rot * M_PI / 180.0); CGContextTranslateCTM(c, -(double)w / 2.0, -(double)h / 2.0); }
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), img.CGImage);
    CGImageRef out = CGBitmapContextCreateImage(c); CGContextRelease(c);
    if (!out) return;
    UIImage *ready = [UIImage imageWithCGImage:out]; CGImageRelease(out);
    _framePosted = YES;
    Main(^{
        self->_framePosted = NO;
        if (!(self->_videoOn && g == self->_vGen)) return;
        if (self->_videoWaiting) { self->_videoWaiting = NO; [self changed]; }
        if (self.onFrame) self.onFrame(ready);
    });
}

#pragma mark Audio (PCM 16 bit mono 16 kHz)

static void SalaAQOutput(void *ud, AudioQueueRef q, AudioQueueBufferRef b) {
    CtlSala *s = (__bridge CtlSala *)ud;
    [s fillBuffer:b queue:q];
}
- (void)fillBuffer:(AudioQueueBufferRef)b queue:(AudioQueueRef)q {
    [_aLock lock];
    NSUInteger n = MIN((NSUInteger)kAQBufBytes, _ring.length);
    if (n) { memcpy(b->mAudioData, _ring.bytes, n); [_ring replaceBytesInRange:NSMakeRange(0, n) withBytes:NULL length:0]; }
    [_aLock unlock];
    if (n < kAQBufBytes) memset((char *)b->mAudioData + n, 0, kAQBufBytes - n);      // coda vuota: silenzio
    b->mAudioDataByteSize = kAQBufBytes;
    AudioQueueEnqueueBuffer(q, b, 0, NULL);
}
- (BOOL)startQueue {
    if (_aq) return YES;
    [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback withOptions:AVAudioSessionCategoryOptionMixWithOthers error:NULL];
    [[AVAudioSession sharedInstance] setActive:YES error:NULL];
    AudioStreamBasicDescription f = {0};
    f.mSampleRate = kRate; f.mFormatID = kAudioFormatLinearPCM; f.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
    f.mChannelsPerFrame = 1; f.mBitsPerChannel = 16; f.mBytesPerFrame = 2; f.mFramesPerPacket = 1; f.mBytesPerPacket = 2;
    AudioQueueRef q = NULL;
    OSStatus e = AudioQueueNewOutput(&f, SalaAQOutput, (__bridge void *)self, CFRunLoopGetMain(), kCFRunLoopCommonModes, 0, &q);
    if (e || !q) { SFLog(@"sala: AudioQueue non creata (%d)", (int)e); return NO; }
    for (int i = 0; i < kAQBuffers; i++) {
        AudioQueueBufferRef b = NULL;
        if (AudioQueueAllocateBuffer(q, kAQBufBytes, &b) == noErr) [self fillBuffer:b queue:q];
    }
    AudioQueueSetParameter(q, kAudioQueueParam_Volume, (AudioQueueParameterValue)_volume);
    if (AudioQueueStart(q, NULL)) { AudioQueueDispose(q, true); SFLog(@"sala: AudioQueue non avviata"); return NO; }
    _aq = q; _aqRunning = YES;
    return YES;
}
- (void)stopQueue {
    if (_aq) { AudioQueueStop(_aq, true); AudioQueueDispose(_aq, true); _aq = NULL; }
    _aqRunning = NO;
    [_aLock lock]; [_ring setLength:0]; [_aLock unlock];
}

- (void)audioData:(NSData *)d gen:(NSInteger)g {
    if (g != _aGen) return;
    _audioBytesGot += (long long)d.length; _aWinBytes += (long long)d.length;
    // livello (RMS) per il contatore del pannello
    const int16_t *smp = d.bytes; NSUInteger ns = d.length / 2; double sum = 0;
    for (NSUInteger i = 0; i < ns; i++) { double v = smp[i]; sum += v * v; }
    if (ns) _audioLevel = MIN(1.0, sqrt(sum / ns) / 6000.0);
    [_aLock lock];
    [_ring appendData:d];
    // oltre 0,4 s in coda si salta avanti (ritardo basso)
    if (_ring.length > kMaxQueueBytes) { NSUInteger drop = (_ring.length - kKeepBytes) & ~(NSUInteger)1; [_ring replaceBytesInRange:NSMakeRange(0, drop) withBytes:NULL length:0]; }
    NSUInteger queued = _ring.length;
    [_aLock unlock];
    _audioBufMs = (long long)(queued * 1000 / (kRate * 2));
    if (!_aqRunning && queued >= kStartBytes) {
        _aqRunning = YES;        // una sola richiesta di avvio
        Main(^{
            if (!(self->_audioOn && g == self->_aGen)) { self->_aqRunning = NO; return; }
            if (![self startQueue]) { [self fatal:NO gen:g text:@"Audio della Sala non avviato su questo iPad"]; return; }
            if (self->_audioWaiting) { self->_audioWaiting = NO; [self changed]; }
        });
    }
    double now = CACurrentMediaTime(), el = now - _aWinStart;
    if (el >= 1.0) { _audioKbps = _aWinBytes / 1024.0 / el; _aWinBytes = 0; _aWinStart = now; [self changedAsync]; }
    if (now - _lastAudioLog > 5) { _lastAudioLog = now; SFLog(@"sala: audio %.1f kB/s, %lld kB ricevuti, coda %lld ms, livello %.2f", _audioKbps, _audioBytesGot / 1024, _audioBufMs, _audioLevel); }
}
@end
