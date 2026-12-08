// Portato da core-tests/.../TestsFixAnalisi2211.kt (cuore Android) — back-port 04/12/2026
// ANDROID (fix analisi 22/11): test dei fix dell'analisi dei bug (analisi-bug/PIANO_TEST A-03, A-04 e area F3).
//   BUG-09: defib_outcome solo con una scarica in attesa di decisione (un secondo esito è rifiutato)
//   BUG-11: 503 «troppe connessioni» con corpo JSON e Retry-After (la richiesta non è stata eseguita: si ritenta)
//   F3:     un'eccezione nell'handler HTTP lascia una riga nel log (prima: 500 muto)
#import "Support.h"
#import "LocalHTTPServer.h"
#import "SFLog.h"
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>

static int Connect(uint16_t port) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = {0}; a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = inet_addr("127.0.0.1");
    if (connect(fd, (struct sockaddr *)&a, sizeof a) != 0) { close(fd); return -1; }
    struct timeval tv = {3, 0}; setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    int one = 1; setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
    return fd;
}
// il 503 arriva subito e la connessione si chiude: si legge quello che è arrivato anche se poi c'è un reset
static NSString *RawGet(uint16_t port, NSString *path, BOOL busy) {
    int fd = Connect(port); if (fd < 0) return @"";
    if (!busy) { NSData *q = [F(@"GET %@ HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n", path) dataUsingEncoding:NSASCIIStringEncoding]; send(fd, q.bytes, q.length, 0); }
    NSMutableData *out = [NSMutableData data]; char b[4096];
    for (;;) { ssize_t n = recv(fd, b, sizeof b, 0); if (n <= 0) break; [out appendBytes:b length:(NSUInteger)n]; }
    close(fd);
    return [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding] ?: @"";
}
static uint16_t FreePort(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = {0}; a.sin_family = AF_INET; a.sin_addr.s_addr = inet_addr("127.0.0.1"); a.sin_port = 0;
    bind(fd, (struct sockaddr *)&a, sizeof a); socklen_t l = sizeof a; getsockname(fd, (struct sockaddr *)&a, &l); close(fd);
    return ntohs(a.sin_port);
}

void testFixAnalisi2211(void) {
    // --- BUG-09 (A-03): esito della scarica
    SimulationState *s = NewState(); NSString *err = nil;
    Cmd(s, @"set_defib_config", @{@"outcome_mode": @"instructor"}, NULL);
    Cmd(s, @"defib_mode", @"manual", NULL); Sensor(s, @"pads", YES); RhythmNow(s, @"vf", NULL);
    CHECK(!Cmd(s, @"defib_outcome", @"sinus", &err) && HASSTR(err, @"no shock awaiting") && EQ([s snapshot].rhythm, @"vf"),
          @"BUG-09: esito senza scarica in attesa rifiutato, il ritmo resta FV");
    Cmd(s, @"defib_charge", nil, NULL); Tick(s, 5); Cmd(s, @"defib_shock", nil, NULL);
    CHECK(BOOLV(G([s stateDictionary][@"defib"], @"outcome_pending")), @"BUG-09: dopo la scarica l'esito è in attesa");
    CHECK(Cmd(s, @"defib_outcome", @"sinus_bradycardia", &err) && PS(s, 7.0) && EQ([s snapshot].rhythm, @"sinus_bradycardia"), @"BUG-09: primo esito eseguito");
    NSString *e2 = nil;
    CHECK(!Cmd(s, @"defib_outcome", @"stay", &e2) && HASSTR(e2, @"no shock awaiting") && EQ([s snapshot].rhythm, @"sinus_bradycardia"),
          @"BUG-09: secondo esito (doppio invio) rifiutato, resta il primo (%@)", e2);
    // annullare l'avanzamento automatico rimette la domanda: lì l'esito torna valido (come in testFunzioni2111)
    SimulationState *s2 = NewState();
    Cmd(s2, @"set_defib_config", @{@"auto_advance": @YES}, NULL);
    Sensor(s2, @"pads", YES); Cmd(s2, @"defib_mode", @"manual", NULL); RhythmNow(s2, @"afib", NULL); Cmd(s2, @"defib_energy", @100, NULL); Cmd(s2, @"defib_sync", @YES, NULL);
    Cmd(s2, @"defib_charge", nil, NULL); Tick(s2, 5); Cmd(s2, @"defib_shock", nil, NULL); [s2 defibRWaveAt:gNow + 0.2];
    CHECK(!Cmd(s2, @"defib_outcome", @"stay", NULL), @"BUG-09: avanzamento automatico già applicato: niente esito in attesa");
    Tick(s2, 1);
    CHECK(Cmd(s2, @"undo_auto_action", nil, &err) && Cmd(s2, @"defib_outcome", @"stay", &err) && EQ([s2 snapshot].rhythm, @"afib"),
          @"BUG-09: dopo «Annulla» dell'automatico l'esito è di nuovo accettato (%@)", err);

    // --- BUG-11 (A-04): 503 con JSON quando i posti sono finiti
    uint16_t port = FreePort();
    NSMutableArray<NSString *> *logged = [NSMutableArray array]; SFLogSink oldSink = SFLogGetSink();
    SFLogSetSink(^(NSString *l) { @synchronized(logged) { [logged addObject:l]; } });
    __block BOOL boom = NO;
    LocalHTTPServer *srv = [[LocalHTTPServer alloc] initWithPort:port handler:^SLHTTPResponse *(SLHTTPRequest *rq) {
        if (boom && [rq.path isEqualToString:@"/boom"]) @throw [NSException exceptionWithName:NSInternalInconsistencyException reason:@"prova F3" userInfo:nil];
        return [SLHTTPResponse status:200 json:@{@"ok": @YES}];
    }];
    @try {
        NSError *se = nil;
        CHECK([srv start:&se], @"server di prova avviato (%@)", se);
        int idle[12]; for (int i = 0; i < 12; i++) idle[i] = Connect(port);
        usleep(300000);
        NSString *r = RawGet(port, @"/x", YES);
        NSRange sep = [r rangeOfString:@"\r\n\r\n"];
        NSString *body = sep.location == NSNotFound ? @"" : [r substringFromIndex:NSMaxRange(sep)];
        id j = [NSJSONSerialization JSONObjectWithData:[body dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
        CHECK([r hasPrefix:@"HTTP/1.1 503"] && HASSTR(r, @"Retry-After: 1") && HASSTR(r, @"application/json") && EQ(G(j, @"error"), @"busy"),
              @"BUG-11: 503 con JSON {error: busy} e Retry-After (%@)", [r stringByReplacingOccurrencesOfString:@"\r\n" withString:@" | "]);
        for (int i = 0; i < 12; i++) if (idle[i] >= 0) close(idle[i]);
        usleep(400000);
        CHECK([RawGet(port, @"/x", NO) hasPrefix:@"HTTP/1.1 200"], @"BUG-11: liberati i posti, la richiesta passa");
        // --- F3: eccezione nell'handler -> 500 + riga nel log
        boom = YES;
        NSString *r5 = RawGet(port, @"/boom", NO);
        usleep(200000);
        NSString *line = nil;
        @synchronized(logged) { for (NSString *l in logged) if (HASSTR(l, @"errore interno") && HASSTR(l, @"/boom")) { line = l; break; } }
        CHECK([r5 hasPrefix:@"HTTP/1.1 500"] && HASSTR(line, @"prova F3"), @"F3: eccezione nell'handler scritta nel log (%@)", line);
    } @finally { [srv stop]; SFLogSetSink(oldSink); }
}
