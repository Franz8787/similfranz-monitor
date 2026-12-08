// Allineato a core-api/src/main/kotlin/it/simulafranz/core/LocalHTTPServer.kt (cuore Android) — back-port 04/12/2026
#import "LocalHTTPServer.h"
#import "SFLog.h"
#include <sys/socket.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>

static const NSUInteger kMaxHeaderBytes = 8 * 1024;
static const NSUInteger kMaxBodyBytes   = 64 * 1024;   // come il collegamento diretto: uno scenario lungo ci sta
// ANDROID (storia sim 22/11): POST /api/v1/archive porta una simulazione salvata (con il registro): fino a 2 MB, 30 s
static const NSUInteger kMaxArchiveBytes = 2 * 1024 * 1024;
static const int64_t    kArchiveTimeoutNs = 30 * NSEC_PER_SEC;
static const NSUInteger kMaxUploadBytes = 8 * 1024 * 1024;       // solo iPad: POST /api/v1/update (pacchetti delle app)
static const int64_t    kUploadTimeoutNs = 90 * NSEC_PER_SEC;
static const int64_t    kTimeoutNs      = 5 * NSEC_PER_SEC;
static const NSUInteger kMaxConnections = 12;    // ANDROID (sala 22/11): 8 + 4 per i flussi in diretta della «Sala» (video e audio)

@implementation SLHTTPRequest
@end

@implementation SLHTTPResponse
+ (instancetype)status:(NSInteger)status json:(id)object {
    NSData *d = nil;
    @try { d = [NSJSONSerialization isValidJSONObject:object] ? [NSJSONSerialization dataWithJSONObject:object options:0 error:NULL] : nil; }
    @catch (NSException *e) { d = nil; }
    return [self status:status type:@"application/json; charset=utf-8" data:d ?: [NSData data]];
}
+ (instancetype)status:(NSInteger)status type:(NSString *)type data:(NSData *)data {
    SLHTTPResponse *r = [SLHTTPResponse new];
    r.status = status; r.contentType = type; r.body = data ?: [NSData data];
    return r;
}
@end

static NSString *SLReason(NSInteger s) {
    switch (s) {
        case 200: return @"OK"; case 204: return @"No Content";
        case 400: return @"Bad Request"; case 401: return @"Unauthorized";
        case 404: return @"Not Found"; case 405: return @"Method Not Allowed";
        case 408: return @"Request Timeout"; case 409: return @"Conflict";
        case 413: return @"Payload Too Large"; case 429: return @"Too Many Requests";
        case 431: return @"Request Header Fields Too Large";
        case 503: return @"Service Unavailable";
        default:  return s < 400 ? @"OK" : @"Error";
    }
}

static SLHTTPResponse *SLErrorBody(NSInteger status, NSString *msg) {
    return [SLHTTPResponse status:status json:@{@"ok": @NO, @"error": msg}];
}

// ANDROID (audit 26/11, RETE-R05): le richieste che leggono o scrivono file grossi (archivio Storia Sim, registro, trend)
// hanno una coda loro: un archivio da 1–2 MB che si salva non ferma più comandi e letture dello stato. Archivio, registro
// e stato sono già protetti ognuno dal proprio @synchronized; fra due richieste «pesanti» resta l'ordine di arrivo.
BOOL SLUsesDiskLock(NSString *path) {
    return [path isEqualToString:@"/api/v1/archive"] || [path isEqualToString:@"/api/v1/log"] || [path isEqualToString:@"/api/v1/trend"];
}
static dispatch_queue_t SLDiskQueue(void) {
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("it.simulafranz.monitor.http.disk", DISPATCH_QUEUE_SERIAL); });
    return q;
}

// ANDROID (fix analisi 22/11, F3): un'eccezione nell'handler diventava un 500 senza nessuna traccia nel log
static SLHTTPResponse *SLCallHandler(SLHTTPHandler handler, SLHTTPRequest *rq) {
    @try { return handler(rq); }
    @catch (NSException *e) {
        @try {
            NSArray *st = e.callStackSymbols;
            NSArray *top = st.count > 4 ? [st subarrayWithRange:NSMakeRange(0, 4)] : st;
            SFLog(@"http: errore interno su %@ %@: %@: %@ @ %@", rq.method, rq.path, e.name, e.reason,
                  [top componentsJoinedByString:@" < "]);
        } @catch (NSException *x) {}
    }
    return nil;
}

#pragma mark - Connessione

@class LocalHTTPServer;
@interface SLHTTPConnection : NSObject
- (instancetype)initWithFD:(int)fd remote:(NSString *)remote queue:(dispatch_queue_t)q
                   handler:(SLHTTPHandler)h onClose:(void (^)(SLHTTPConnection *))onClose;
- (void)startReading;
- (void)close;
@end

@implementation SLHTTPConnection {
    int _fd;
    NSString *_remote;
    dispatch_queue_t _queue;
    dispatch_source_t _readSource;
    SLHTTPHandler _handler;
    void (^_onClose)(SLHTTPConnection *);
    NSMutableData *_buffer;
    NSInteger _headerEnd;       // indice fine header (dopo \r\n\r\n), -1 se non ancora
    NSUInteger _contentLength;
    BOOL _closed, _responded, _upload;
    BOOL _archive;              // ANDROID (storia sim 22/11): POST /api/v1/archive
    BOOL _handling;             // richiesta «pesante» in corso sulla coda del disco
    BOOL _streaming;            // ANDROID (sala 22/11): flusso in diretta in corso (il socket lo libera chi scrive)
    BOOL _suspended, _fdReleased;
}

- (instancetype)initWithFD:(int)fd remote:(NSString *)remote queue:(dispatch_queue_t)q
                   handler:(SLHTTPHandler)h onClose:(void (^)(SLHTTPConnection *))onClose {
    if ((self = [super init])) {
        _fd = fd; _remote = [remote copy]; _queue = q; _handler = h; _onClose = [onClose copy];
        _buffer = [NSMutableData dataWithCapacity:1024];
        _headerEnd = -1;
    }
    return self;
}

- (void)startReading {
    _readSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)_fd, 0, _queue);
    __weak SLHTTPConnection *weakSelf = self;
    int fd = _fd;
    dispatch_source_set_event_handler(_readSource, ^{ [weakSelf readAvailable]; });
    dispatch_source_set_cancel_handler(_readSource, ^{ close(fd); });   // unico punto di chiusura del socket
    dispatch_resume(_readSource);
    // timeout complessivo della richiesta (protezione da client lenti)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kTimeoutNs), _queue, ^{
        SLHTTPConnection *s = weakSelf;
        if (s && !s->_closed && !s->_responded && !s->_handling && !s->_upload && !s->_archive) [s respond:SLErrorBody(408, @"request timeout")];
    });
}

// lettura ferma mentre l'handler lavora altrove o mentre il flusso in diretta scrive (la sorgente non deve girare a vuoto)
- (void)suspendReading { if (_readSource && !_suspended) { dispatch_suspend(_readSource); _suspended = YES; } }

- (void)readAvailable {
    if (_closed || _responded || _handling) return;
    uint8_t buf[4096];
    ssize_t n = read(_fd, buf, sizeof buf);
    if (n == 0) { [self close]; return; }
    if (n < 0) { if (errno != EAGAIN && errno != EINTR) [self close]; return; }
    [_buffer appendBytes:buf length:(NSUInteger)n];

    if (_headerEnd < 0) {
        NSData *sep = [@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
        NSRange r = [_buffer rangeOfData:sep options:0 range:NSMakeRange(0, _buffer.length)];
        if (r.location == NSNotFound) {
            if (_buffer.length > kMaxHeaderBytes) [self respond:SLErrorBody(431, @"headers too large")];
            return;
        }
        _headerEnd = (NSInteger)(r.location + r.length);
        if ((NSUInteger)_headerEnd > kMaxHeaderBytes) { [self respond:SLErrorBody(431, @"headers too large")]; return; }
    }
    SLHTTPRequest *req = [self parseHeaders];
    if (!req) { [self respond:SLErrorBody(400, @"malformed request")]; return; }
    if (_contentLength > [self maxBody]) { [self respond:SLErrorBody(413, @"payload too large")]; return; }
    NSUInteger have = _buffer.length - (NSUInteger)_headerEnd;
    if (have < _contentLength) return;   // attendo il resto del body
    req.body = [_buffer subdataWithRange:NSMakeRange((NSUInteger)_headerEnd, _contentLength)];

    if (SLUsesDiskLock(req.path)) {      // ANDROID (audit 26/11, RETE-R05): coda del disco
        _handling = YES;
        [self suspendReading];
        SLHTTPHandler h = _handler; dispatch_queue_t q = _queue;
        dispatch_async(SLDiskQueue(), ^{
            SLHTTPResponse *resp = SLCallHandler(h, req);
            dispatch_async(q, ^{
                self->_handling = NO;
                [self respond:resp ?: SLErrorBody(500, @"internal error")];
            });
        });
        return;
    }
    SLHTTPResponse *resp = SLCallHandler(_handler, req);
    [self respond:resp ?: SLErrorBody(500, @"internal error")];
}

- (NSUInteger)maxBody { return _upload ? kMaxUploadBytes : _archive ? kMaxArchiveBytes : kMaxBodyBytes; }

- (SLHTTPRequest *)parseHeaders {
    NSString *head = [[NSString alloc] initWithData:[_buffer subdataWithRange:NSMakeRange(0, (NSUInteger)_headerEnd)]
                                           encoding:NSISOLatin1StringEncoding];
    NSArray<NSString *> *lines = [head componentsSeparatedByString:@"\r\n"];
    if (lines.count < 1) return nil;
    NSArray<NSString *> *parts = [lines[0] componentsSeparatedByString:@" "];
    if (parts.count != 3 || ![parts[2] hasPrefix:@"HTTP/1."]) return nil;
    NSString *target = parts[1];
    if (![target hasPrefix:@"/"] || target.length > 1024) return nil;

    SLHTTPRequest *req = [SLHTTPRequest new];
    req.method = [parts[0] uppercaseString];
    NSRange q = [target rangeOfString:@"?"];
    req.path  = q.location == NSNotFound ? target : [target substringToIndex:q.location];
    req.query = q.location == NSNotFound ? @"" : [target substringFromIndex:q.location + 1];
    req.remoteAddress = _remote;

    NSMutableDictionary *h = [NSMutableDictionary dictionary];
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        if (line.length == 0) continue;
        NSRange c = [line rangeOfString:@":"];
        if (c.location == NSNotFound) return nil;
        NSString *k = [[line substringToIndex:c.location] lowercaseString];
        NSString *v = [[line substringFromIndex:c.location + 1]
                       stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        h[k] = v;
    }
    req.headers = h;
    NSString *cl = h[@"content-length"];
    if (cl) {
        NSScanner *sc = [NSScanner scannerWithString:cl];
        long long len = -1;
        if (![sc scanLongLong:&len] || !sc.isAtEnd || len < 0) return nil;
        BOOL post = [req.method isEqualToString:@"POST"];
        BOOL upload = post && [req.path isEqualToString:@"/api/v1/update"];
        BOOL ar = post && [req.path isEqualToString:@"/api/v1/archive"];      // ANDROID (storia sim 22/11)
        if ((upload && !_upload) || (ar && !_archive)) {   // un pacchetto/un archivio è più grande e più lento: limite e tempo dedicati
            if (upload) _upload = YES; else _archive = YES;
            __weak SLHTTPConnection *weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, upload ? kUploadTimeoutNs : kArchiveTimeoutNs), _queue, ^{
                SLHTTPConnection *c = weakSelf;
                if (c && !c->_closed && !c->_responded && !c->_handling) [c respond:SLErrorBody(408, @"request timeout")];
            });
        }
        _contentLength = (NSUInteger)MIN(len, (long long)[self maxBody] + 1);
    } else {
        _contentLength = 0;
    }
    if (h[@"transfer-encoding"]) return nil;   // chunked non supportato
    return req;
}

// scrittura bloccante con timeout di invio di 5 s (su code di rete, mai sul main thread). NO = client andato.
static BOOL SLWriteAll(int fd, const uint8_t *p, size_t left) {
    while (left > 0) {
        ssize_t w = write(fd, p, left);
        if (w < 0) { if (errno == EINTR) continue; return NO; }
        if (w == 0) return NO;
        p += w; left -= (size_t)w;
    }
    return YES;
}

- (void)respond:(SLHTTPResponse *)resp {
    if (_closed || _responded) return;
    _responded = YES;

    NSMutableString *head = [NSMutableString stringWithFormat:@"HTTP/1.1 %ld %@\r\n", (long)resp.status, SLReason(resp.status)];
    [head appendFormat:@"Content-Type: %@\r\n", resp.contentType ?: @"text/plain"];
    SLHTTPStreamBody live = resp.stream;
    if (!live) [head appendFormat:@"Content-Length: %lu\r\n", (unsigned long)resp.body.length];
    [head appendString:@"Connection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\n"];
    [resp.extraHeaders enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
        [head appendFormat:@"%@: %@\r\n", k, v];
    }];
    [head appendString:@"\r\n"];
    NSData *headData = [head dataUsingEncoding:NSASCIIStringEncoding allowLossyConversion:YES];

    int flags = fcntl(_fd, F_GETFL, 0);
    fcntl(_fd, F_SETFL, flags & ~O_NONBLOCK);
    struct timeval tv = { 5, 0 };
    setsockopt(_fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
    if (live) { [self streamLive:headData body:live]; return; }     // ANDROID (sala 22/11)

    NSMutableData *out = [headData mutableCopy];
    [out appendData:resp.body];
    SLWriteAll(_fd, out.bytes, out.length);
    [self close];
}

// ANDROID (sala 22/11): flusso in diretta. Ogni scrittura ha 5 s (SO_SNDTIMEO): client che non legge più o rete caduta =
// errore di scrittura e il flusso finisce. Il socket resta aperto finché il corpo non ritorna (lo chiude finishStream).
- (void)streamLive:(NSData *)head body:(SLHTTPStreamBody)body {
    _streaming = YES;
    [self suspendReading];
    int fd = _fd;
    int sndbuf = 64 * 1024;
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &sndbuf, sizeof sndbuf);
    __weak SLHTTPConnection *weakSelf = self;
    __block BOOL dead = NO;
    SLHTTPStreamWrite write = ^BOOL(NSData *chunk) {
        if (dead) return NO;
        SLHTTPConnection *s = weakSelf;
        if (!s || [s isGone]) { dead = YES; return NO; }
        if (chunk.length && !SLWriteAll(fd, chunk.bytes, chunk.length)) { dead = YES; return NO; }
        return YES;
    };
    dispatch_queue_t lq = dispatch_queue_create("it.simulafranz.monitor.http.live", DISPATCH_QUEUE_SERIAL);
    dispatch_set_target_queue(lq, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
    dispatch_queue_t q = _queue;
    dispatch_async(lq, ^{
        @try { if (write(head)) body(write); }
        @catch (NSException *e) { SFLog(@"http: errore nel flusso in diretta: %@: %@", e.name, e.reason); }
        dispatch_async(q, ^{ [self finishStream]; });
    });
}

- (BOOL)isGone { @synchronized (self) { return _closed; } }

- (void)finishStream {
    _streaming = NO;
    if (!_closed) [self close];
    else [self releaseFD];
}

// libera il socket una volta sola (la sorgente di lettura lo chiude nel suo cancel handler)
- (void)releaseFD {
    if (_fdReleased) return;
    _fdReleased = YES;
    if (_readSource) {
        dispatch_source_cancel(_readSource);
        if (_suspended) { dispatch_resume(_readSource); _suspended = NO; }
        _readSource = nil;
    } else close(_fd);
}

- (void)close {
    @synchronized (self) {
        if (_closed) return;
        _closed = YES;
    }
    shutdown(_fd, SHUT_RDWR);
    if (!_streaming) [self releaseFD];          // con un flusso aperto il socket lo libera finishStream
    if (_onClose) _onClose(self);
    _onClose = nil;
}
@end

#pragma mark - Server

@implementation LocalHTTPServer {
    SLHTTPHandler _handler;
    dispatch_queue_t _queue;
    dispatch_source_t _acceptSource;
    int _listenFD;
    NSMutableSet<SLHTTPConnection *> *_connections;
}

- (instancetype)initWithPort:(uint16_t)port handler:(SLHTTPHandler)handler {
    if ((self = [super init])) {
        _port = port; _handler = [handler copy];
        _queue = dispatch_queue_create("it.simulafranz.monitor.http", DISPATCH_QUEUE_SERIAL);
        _listenFD = -1;
        _connections = [NSMutableSet set];
    }
    return self;
}

- (NSError *)posixError:(NSString *)what {
    return [NSError errorWithDomain:NSPOSIXErrorDomain code:errno
                           userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"HTTP server %@: %s", what, strerror(errno)]}];
}

- (BOOL)start:(NSError **)error {
    if (_running) return YES;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) { if (error) *error = [self posixError:@"socket"]; return NO; }
    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof yes);
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof addr);
    addr.sin_len = sizeof addr;
    addr.sin_family = AF_INET;
    addr.sin_port = htons(_port);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(fd, (struct sockaddr *)&addr, sizeof addr) < 0 || listen(fd, 16) < 0) {
        if (error) *error = [self posixError:@"bind/listen"];
        close(fd);
        return NO;
    }
    fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK);
    _listenFD = fd;

    _acceptSource = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, _queue);
    __weak LocalHTTPServer *weakSelf = self;
    dispatch_source_set_event_handler(_acceptSource, ^{ [weakSelf acceptConnections]; });
    dispatch_source_set_cancel_handler(_acceptSource, ^{ close(fd); });
    dispatch_resume(_acceptSource);
    _running = YES;
    return YES;
}

- (void)acceptConnections {
    for (;;) {
        struct sockaddr_in peer; socklen_t len = sizeof peer;
        int c = accept(_listenFD, (struct sockaddr *)&peer, &len);
        if (c < 0) return;   // EAGAIN: nessun'altra connessione in coda
        int yes = 1;
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof yes);
        setsockopt(c, IPPROTO_TCP, TCP_NODELAY, &yes, sizeof yes);
        fcntl(c, F_SETFL, fcntl(c, F_GETFL, 0) | O_NONBLOCK);
        char ip[INET_ADDRSTRLEN] = "?";
        inet_ntop(AF_INET, &peer.sin_addr, ip, sizeof ip);

        if (_connections.count >= kMaxConnections) {
            // ANDROID (fix analisi 22/11, BUG-11): 503 con corpo JSON e Retry-After: la richiesta NON è stata letta né
            // eseguita, i client (controller, web regia) la ritentano da soli invece di buttarla come un rifiuto
            static const char bb[] = "{\"ok\":false,\"error\":\"busy\",\"message\":\"monitor occupato (troppe connessioni): riprova\"}";
            NSString *busy = [NSString stringWithFormat:@"HTTP/1.1 503 Service Unavailable\r\nContent-Type: application/json; charset=utf-8\r\n"
                              "Retry-After: 1\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n%s", (unsigned long)(sizeof bb - 1), bb];
            NSData *d = [busy dataUsingEncoding:NSUTF8StringEncoding];
            fcntl(c, F_SETFL, fcntl(c, F_GETFL, 0) & ~O_NONBLOCK);
            struct timeval tv = { 1, 0 };
            setsockopt(c, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv);
            SLWriteAll(c, d.bytes, d.length);
            close(c);
            continue;
        }
        __weak LocalHTTPServer *weakSelf = self;
        SLHTTPConnection *conn = [[SLHTTPConnection alloc] initWithFD:c remote:@(ip) queue:_queue handler:_handler
                                                              onClose:^(SLHTTPConnection *closed) {
            LocalHTTPServer *s = weakSelf;
            if (s) [s->_connections removeObject:closed];
        }];
        [_connections addObject:conn];
        [conn startReading];
    }
}

- (void)stop {
    if (!_running) return;
    _running = NO;
    dispatch_sync(_queue, ^{
        if (self->_acceptSource) { dispatch_source_cancel(self->_acceptSource); self->_acceptSource = nil; }
        self->_listenFD = -1;
        for (SLHTTPConnection *c in [self->_connections copy]) [c close];
        [self->_connections removeAllObjects];
    });
}

- (void)dealloc { [self stop]; }
@end
