#import "SFNetUpdate.h"
#import "SFUpdate.h"
#include <CommonCrypto/CommonDigest.h>
#include <sys/mount.h>
#include <sys/stat.h>

static const long long kMaxDeb = 64LL * 1024 * 1024;     // come l'aiutante

static BOOL Matches(NSString *s, NSString *re) {
    if (![s isKindOfClass:[NSString class]]) return NO;
    return [s rangeOfString:re options:NSRegularExpressionSearch].location != NSNotFound;
}

@implementation SFNetUpdate

+ (NSString *)sha256Hex:(NSData *)data {
    unsigned char h[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, h);
    NSMutableString *s = [NSMutableString stringWithCapacity:64];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [s appendFormat:@"%02x", h[i]];
    return s;
}

+ (BOOL)isTestBuild {
#ifdef SF_UPDATE_TEST_URL
    return YES;
#else
    return NO;
#endif
}

+ (NSString *)apiBase {
#ifdef SF_UPDATE_TEST_URL
    return @SF_UPDATE_TEST_URL;
#else
    return @"https://api.github.com";
#endif
}

+ (BOOL)allowedURL:(NSURL *)url {
#ifdef SF_UPDATE_TEST_URL
    NSURL *t = [NSURL URLWithString:@SF_UPDATE_TEST_URL];
    if ([url.host isEqualToString:t.host] && [url.port isEqual:t.port] && [url.scheme isEqualToString:t.scheme]) return YES;
#endif
    if (![[url.scheme lowercaseString] isEqualToString:@"https"]) return NO;
    NSString *h = [url.host lowercaseString] ?: @"";
    if (url.port && url.port.integerValue != 443) return NO;
    return [h isEqualToString:@"api.github.com"] || [h isEqualToString:@"github.com"] || [h hasSuffix:@".githubusercontent.com"];
}

+ (BOOL)validRepo:(NSString *)repo {
    return Matches(repo, @"^[A-Za-z0-9-]{1,39}/[A-Za-z0-9._-]{1,100}$") && ![repo hasSuffix:@"/."] && ![repo hasSuffix:@"/.."];
}

+ (NSMutableURLRequest *)latestRequestForRepo:(NSString *)repo edition:(NSString *)edition token:(NSString *)token error:(NSString **)error {
    if (![self validRepo:repo]) { if (error) *error = @"repository delle versioni non indicata in questa build"; return nil; }
    BOOL priv = [edition isEqualToString:@"privata"];
    if (!priv && ![edition isEqualToString:@"pubblica"]) { if (error) *error = @"edizione sconosciuta"; return nil; }
    NSString *tok = [token stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (priv && !tok.length) { if (error) *error = @"Edizione privata: manca la chiave della tua repository. Inseriscila da ☰ › Aggiornamenti › «Inserisci la chiave della repository»."; return nil; }
    if (priv && !Matches(tok, @"^[A-Za-z0-9_]{20,255}$")) { if (error) *error = @"la chiave inserita non ha il formato di un token GitHub"; return nil; }
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"%@/repos/%@/releases/latest", [self apiBase], repo]];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:u cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:30];
    [r setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [r setValue:@"similFranz-aggiornamenti" forHTTPHeaderField:@"User-Agent"];
    if (priv) [r setValue:[@"token " stringByAppendingString:tok] forHTTPHeaderField:@"Authorization"];   // MAI per la pubblica
    return r;
}

+ (NSString *)packageForApp:(NSString *)app {
    NSDictionary *m = @{@"monitor": @"it.simulafranz.monitor", @"controller": @"it.simulafranz.controller", @"pocket": @"it.simulafranz.pocket"};
    return [app isKindOfClass:[NSString class]] ? m[app] : nil;
}

+ (NSDictionary *)parseManifest:(NSData *)json error:(NSString **)error {
    id m = json.length && json.length < 256 * 1024 ? [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL] : nil;
    NSString *e = nil;
    if (![m isKindOfClass:[NSDictionary class]]) e = @"latest.json illeggibile";
    else if (![m[@"schema"] isEqual:@1]) e = @"latest.json di un formato più nuovo: aggiorna l'app dal computer";
    else if (![@[@"pubblica", @"privata"] containsObject:m[@"edition"] ?: @""]) e = @"latest.json senza edizione";
    else if (![m[@"apps"] isKindOfClass:[NSDictionary class]] || ![m[@"apps"] count]) e = @"latest.json senza app";
    if (!e) {
        for (NSString *app in m[@"apps"]) {
            NSDictionary *a = m[@"apps"][app];
            NSString *pkg = [self packageForApp:app];
            if (!pkg) continue;                                                    // app futura: ignorata
            if (![a isKindOfClass:[NSDictionary class]]) { e = @"latest.json: voce non valida"; break; }
            NSString *v = a[@"version"];
            if (![a[@"package"] isEqual:pkg]) e = @"pacchetto non corrispondente";
            else if (!Matches(v, @"^[0-9]{1,4}(\\.[0-9]{1,4}){0,3}$")) e = @"versione non valida";
            else if (!Matches(a[@"file"], @"^it\\.simulafranz\\.[a-z]+_[0-9.]+_iphoneos-arm\\.deb$") || ![a[@"file"] hasPrefix:[pkg stringByAppendingString:@"_"]]) e = @"nome del file non valido";
            else if (!Matches(a[@"sha256"], @"^[0-9a-f]{64}$")) e = @"SHA-256 non valido";
            else if (![a[@"size"] isKindOfClass:[NSNumber class]] || [a[@"size"] longLongValue] <= 0 || [a[@"size"] longLongValue] > kMaxDeb) e = @"dimensione non valida";
            else if (a[@"min_ios"] && !Matches(a[@"min_ios"], @"^[0-9]{1,2}(\\.[0-9]{1,2}){0,2}$")) e = @"versione minima di iOS non valida";
            else if (a[@"notes"] && ![a[@"notes"] isKindOfClass:[NSString class]]) e = @"note non valide";
            else if (a[@"url"] && !([a[@"url"] isKindOfClass:[NSString class]] && [self allowedURL:[NSURL URLWithString:a[@"url"]]])) e = @"indirizzo del file non ammesso (solo HTTPS su GitHub)";
            if (e) { e = [NSString stringWithFormat:@"latest.json, %@: %@", app, e]; break; }
        }
    }
    if (e) { if (error) *error = e; return nil; }
    return m;
}

+ (NSDictionary *)offerIn:(NSDictionary *)manifest app:(NSString *)app edition:(NSString *)edition installed:(NSString *)installed
                      ios:(NSString *)ios reason:(NSString **)reason {
    NSString *why = nil; NSDictionary *a = nil;
    if (![manifest[@"edition"] isEqual:edition]) why = [NSString stringWithFormat:@"la versione pubblicata è dell'edizione %@, questa è %@", manifest[@"edition"], edition];
    else if (!(a = manifest[@"apps"][app]) || ![self packageForApp:app]) why = @"nessuna versione pubblicata per questa app";
    else if (installed.length && [SFUpdate compareVersion:a[@"version"] to:installed] != NSOrderedDescending)
        why = [NSString stringWithFormat:@"già aggiornata (%@)", installed];
    else if (a[@"min_ios"] && ios.length && [SFUpdate compareVersion:ios to:a[@"min_ios"]] == NSOrderedAscending)
        why = [NSString stringWithFormat:@"la %@ richiede iOS %@ (qui %@)", a[@"version"], a[@"min_ios"], ios];
    if (why) { if (reason) *reason = why; return nil; }
    return a;
}

+ (NSString *)checkDeb:(NSData *)deb entry:(NSDictionary *)entry edition:(NSString *)edition installed:(NSString *)installed {
    if ((long long)deb.length != [entry[@"size"] longLongValue]) return @"file scaricato incompleto o diverso (dimensione)";
    if (![[self sha256Hex:deb] isEqualToString:entry[@"sha256"]]) return @"il controllo SHA-256 non torna: file alterato o danneggiato, non lo installo";
    NSString *err = nil;
    NSDictionary *f = [SFUpdate inspectDeb:deb allowed:@[entry[@"package"] ?: @""] error:&err];
    if (!f) return err;
    if (![f[@"Version"] isEqualToString:entry[@"version"]]) return @"la versione nel pacchetto non è quella annunciata";
    if (installed.length && [SFUpdate compareVersion:f[@"Version"] to:installed] != NSOrderedDescending) return @"il pacchetto non è più nuovo di quello installato";
    NSString *ed = f[@"X-SimilFranz-Edizione"];
    // il monitor ha sempre l'edizione nel pacchetto; controller e Pocket sono uguali per tutti (campo assente = va bene)
    if ([entry[@"package"] isEqualToString:@"it.simulafranz.monitor"] && !ed) ed = @"pubblica";
    if (ed && ![ed isEqualToString:edition]) return [NSString stringWithFormat:@"pacchetto dell'edizione %@: questa app è dell'edizione %@, non lo installo", ed, edition];
    return nil;
}

+ (NSString *)spaceProblemForDebSize:(long long)size freeRoot:(long long)freeRoot freeVar:(long long)freeVar {
    long long needRoot = size * 3 + 30LL * 1024 * 1024;     // app scompattata (circa 1,6 volte) + margine
    long long needVar = size * 3 + 20LL * 1024 * 1024;      // pacchetto scaricato, copia per l'aiutante, copia della versione installata
    if (freeRoot >= 0 && freeRoot < needRoot)
        return [NSString stringWithFormat:@"spazio insufficiente sul disco di sistema: liberi %lld MB, servono %lld MB", freeRoot >> 20, needRoot >> 20];
    if (freeVar >= 0 && freeVar < needVar)
        return [NSString stringWithFormat:@"spazio insufficiente: liberi %lld MB, servono %lld MB", freeVar >> 20, needVar >> 20];
    return nil;
}

+ (long long)freeBytesAt:(NSString *)path {
    struct statfs s;
    if (statfs(path.fileSystemRepresentation, &s) != 0) return -1;
    return (long long)s.f_bavail * (long long)s.f_bsize;
}

+ (BOOL)shouldAutoCheckLast:(NSDate *)last now:(NSDate *)now scenarioRunning:(BOOL)running {
    if (running) return NO;
    if (!last || [now timeIntervalSinceDate:last] < 0) return YES;                     // mai fatto, o orologio tornato indietro
    NSCalendar *c = [NSCalendar currentCalendar];
    return ![c isDate:last inSameDayAsDate:now];
}

+ (NSString *)describeNetworkError:(NSError *)error {
    if (![error.domain isEqualToString:NSURLErrorDomain]) return error.localizedDescription ?: @"errore di rete";
    switch (error.code) {
        case NSURLErrorNotConnectedToInternet: case NSURLErrorNetworkConnectionLost: case NSURLErrorCannotFindHost:
        case NSURLErrorDNSLookupFailed: case NSURLErrorCannotConnectToHost: case NSURLErrorInternationalRoamingOff:
            return @"Nessuna connessione a internet: collegati a una rete Wi-Fi con internet e riprova.";
        case NSURLErrorTimedOut: return @"GitHub non risponde (internet lento o assente): riprova fra poco.";
        case NSURLErrorSecureConnectionFailed: case NSURLErrorServerCertificateUntrusted: case NSURLErrorServerCertificateHasBadDate:
        case NSURLErrorServerCertificateNotYetValid: case NSURLErrorServerCertificateHasUnknownRoot:
            return @"Connessione sicura con GitHub non riuscita: controlla che data e ora del tablet siano giuste e riprova.";
        case NSURLErrorCancelled: return @"annullato";
        default: return [NSString stringWithFormat:@"GitHub non raggiungibile (errore di rete %ld): controlla la connessione e riprova.", (long)error.code];
    }
}

#pragma mark - sul dispositivo

static NSString *TokenPath(void) {
    NSString *lib = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject;
    return [lib stringByAppendingPathComponent:@"similFranz-chiave-aggiornamenti"];
}
+ (NSString *)savedToken {
    NSString *t = [NSString stringWithContentsOfFile:TokenPath() encoding:NSUTF8StringEncoding error:NULL];
    t = [t stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return t.length ? t : nil;
}
+ (void)saveToken:(NSString *)token {
    NSString *t = [token stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [[NSFileManager defaultManager] removeItemAtPath:TokenPath() error:NULL];
    if (!t.length) return;
    [[NSFileManager defaultManager] createFileAtPath:TokenPath() contents:[t dataUsingEncoding:NSUTF8StringEncoding]
                                          attributes:@{NSFilePosixPermissions: @0600}];
}
+ (NSDate *)lastCheck { return [[NSUserDefaults standardUserDefaults] objectForKey:@"SFNetUpdateLastCheck"]; }
+ (void)setLastCheck:(NSDate *)date { [[NSUserDefaults standardUserDefaults] setObject:date forKey:@"SFNetUpdateLastCheck"]; }

static NSString *CacheFile(NSString *fmt, NSString *app) {
    return [NSString stringWithFormat:fmt, app];
}
+ (void)confirmStartupForApp:(NSString *)shortName version:(NSString *)version after:(NSTimeInterval)delay {
    NSString *path = CacheFile(@"/var/mobile/Library/Caches/similfranz-avvio-%@.ok", shortName);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [version writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    });
}
+ (NSString *)takeOutcomeForApp:(NSString *)shortName {
    NSString *path = CacheFile(@"/var/mobile/Library/Caches/similfranz-esito-%@.txt", shortName);
    NSDictionary *a = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    if (!a) return nil;
    NSString *key = [NSString stringWithFormat:@"%.0f", a.fileModificationDate.timeIntervalSince1970];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([[d stringForKey:@"SFNetUpdateOutcomeShown"] isEqualToString:key]) return nil;
    [d setObject:key forKey:@"SFNetUpdateOutcomeShown"];
    NSString *t = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    t = [t stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return t.length ? t : nil;
}
+ (NSString *)iosVersion {
    NSOperatingSystemVersion v = [NSProcessInfo processInfo].operatingSystemVersion;
    return [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion];
}
@end

#pragma mark - scaricamento

@interface SFNetUpdater () <NSURLSessionDataDelegate>
@end

@implementation SFNetUpdater {
    NSString *_token;
    NSURLSession *_session;
    NSDictionary<NSString *, NSString *> *_assets;      // nome del file -> URL API dell'asset
    NSURLSessionDataTask *_task;
    NSMutableData *_buf;
    long long _expected;
    void (^_progress)(double);
    void (^_finish)(NSData *, NSHTTPURLResponse *, NSError *);
}

- (instancetype)initWithRepo:(NSString *)repo edition:(NSString *)edition token:(NSString *)token {
    if ((self = [super init])) {
        _repo = [repo copy]; _edition = [edition copy];
        _token = [edition isEqualToString:@"privata"] ? [token copy] : nil;          // la pubblica non manda MAI la chiave
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        c.timeoutIntervalForRequest = 30; c.timeoutIntervalForResource = 600;
        c.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        _session = [NSURLSession sessionWithConfiguration:c delegate:self delegateQueue:[NSOperationQueue mainQueue]];
    }
    return self;
}

- (void)cancel { [_task cancel]; _task = nil; [_session invalidateAndCancel]; _session = nil; }

- (void)get:(NSURLRequest *)req limit:(long long)limit progress:(void (^)(double))progress done:(void (^)(NSData *, NSHTTPURLResponse *, NSError *))done {
    if (!_session || ![SFNetUpdate allowedURL:req.URL]) { done(nil, nil, [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]); return; }
    _buf = [NSMutableData data]; _expected = limit; _progress = progress; _finish = done;
    _task = [_session dataTaskWithRequest:req]; [_task resume];
}

- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)resp
        newRequest:(NSURLRequest *)req completionHandler:(void (^)(NSURLRequest *))handler {
    if (![SFNetUpdate allowedURL:req.URL]) { handler(nil); return; }       // solo GitHub, solo HTTPS
    NSMutableURLRequest *r = [req mutableCopy];
    if (![req.URL.host isEqualToString:task.originalRequest.URL.host]) [r setValue:nil forHTTPHeaderField:@"Authorization"];   // la chiave resta a GitHub API
    handler(r);
}

- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveData:(NSData *)data {
    if (t != _task) return;
    [_buf appendData:data];
    if ((long long)_buf.length > _expected) { [t cancel]; return; }
    if (_progress && _expected > 0) _progress(MIN(1.0, (double)_buf.length / _expected));
}

- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)error {
    if (t != _task) return;
    _task = nil;
    void (^f)(NSData *, NSHTTPURLResponse *, NSError *) = _finish; _finish = nil; _progress = nil;
    if ((long long)_buf.length > _expected) error = [NSError errorWithDomain:@"similFranz" code:1 userInfo:@{NSLocalizedDescriptionKey: @"file più grande del previsto"}];
    if (f) f(error ? nil : _buf, (NSHTTPURLResponse *)t.response, error);
}

- (NSMutableURLRequest *)assetRequest:(NSString *)url {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url] cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:30];
    [r setValue:@"application/octet-stream" forHTTPHeaderField:@"Accept"];
    [r setValue:@"similFranz-aggiornamenti" forHTTPHeaderField:@"User-Agent"];
    if (_token) [r setValue:[@"token " stringByAppendingString:_token] forHTTPHeaderField:@"Authorization"];
    return r;
}

- (void)fetchManifest:(void (^)(NSDictionary *, NSString *))done {
    NSString *err = nil;
    NSMutableURLRequest *req = [SFNetUpdate latestRequestForRepo:_repo edition:_edition token:_token error:&err];
    if (!req) { done(nil, err); return; }
    BOOL priv = [_edition isEqualToString:@"privata"];
    __weak SFNetUpdater *me = self;
    [self get:req limit:2 * 1024 * 1024 progress:nil done:^(NSData *d, NSHTTPURLResponse *r, NSError *e) {
        SFNetUpdater *s = me; if (!s) return;
        if (e) { done(nil, [SFNetUpdate describeNetworkError:e]); return; }
        if (r.statusCode == 401) { done(nil, @"La chiave della repository non è valida o è scaduta: creane una nuova su GitHub e inseriscila da ☰ › Aggiornamenti."); return; }
        if (r.statusCode == 403 || r.statusCode == 429) { done(nil, @"GitHub chiede di aspettare (troppi controlli da questa rete): riprova fra un'ora."); return; }
        if (r.statusCode == 404) { done(nil, priv ? @"Repository privata non trovata, oppure la chiave non dà accesso a quella repository: controlla la chiave." : @"Su GitHub non c'è ancora nessuna versione pubblicata."); return; }
        id rel = r.statusCode == 200 ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        if (![rel isKindOfClass:[NSDictionary class]] || ![rel[@"assets"] isKindOfClass:[NSArray class]]) { done(nil, [NSString stringWithFormat:@"risposta di GitHub inattesa (%ld)", (long)r.statusCode]); return; }
        NSMutableDictionary *assets = [NSMutableDictionary dictionary];
        for (NSDictionary *a in rel[@"assets"])
            if ([a isKindOfClass:[NSDictionary class]] && [a[@"name"] isKindOfClass:[NSString class]] && [a[@"url"] isKindOfClass:[NSString class]]) assets[a[@"name"]] = a[@"url"];
        s->_assets = assets;
        NSString *mu = assets[@"latest.json"];
        if (!mu) { done(nil, @"l'ultima versione pubblicata non ha latest.json (pubblicala con prepara-release.sh)"); return; }
        [s get:[s assetRequest:mu] limit:256 * 1024 progress:nil done:^(NSData *md, NSHTTPURLResponse *mr, NSError *me2) {
            SFNetUpdater *t = me; if (!t) return;
            if (me2) { done(nil, [SFNetUpdate describeNetworkError:me2]); return; }
            if (mr.statusCode != 200) { done(nil, [NSString stringWithFormat:@"latest.json non scaricato (%ld)", (long)mr.statusCode]); return; }
            NSString *perr = nil;
            NSDictionary *m = [SFNetUpdate parseManifest:md error:&perr];
            if (!m) { done(nil, perr); return; }
            if (![m[@"edition"] isEqualToString:t->_edition]) { done(nil, [NSString stringWithFormat:@"la repository contiene l'edizione %@, questa app è %@: ignorata", m[@"edition"], t->_edition]); return; }
            t->_manifest = m;
            done(m, nil);
        }];
    }];
}

- (void)download:(NSDictionary *)entry installed:(NSString *)installed progress:(void (^)(double))progress done:(void (^)(NSData *, NSString *))done {
    NSString *url = _assets[entry[@"file"] ?: @""];
    if (!url) { done(nil, [NSString stringWithFormat:@"%@ non è allegato all'ultima versione pubblicata", entry[@"file"]]); return; }
    long long size = [entry[@"size"] longLongValue];
    NSString *space = [SFNetUpdate spaceProblemForDebSize:size freeRoot:[SFNetUpdate freeBytesAt:@"/"] freeVar:[SFNetUpdate freeBytesAt:@"/var/mobile"]];
    if (space) { done(nil, space); return; }
    NSString *edition = _edition;
    [self get:[self assetRequest:url] limit:size progress:progress done:^(NSData *d, NSHTTPURLResponse *r, NSError *e) {
        if (e) { done(nil, [SFNetUpdate describeNetworkError:e]); return; }
        if (r.statusCode != 200) { done(nil, [NSString stringWithFormat:@"download non riuscito (%ld)", (long)r.statusCode]); return; }
        NSString *bad = [SFNetUpdate checkDeb:d entry:entry edition:edition installed:installed];
        if (bad) { done(nil, bad); return; }
        done(d, nil);
    }];
}
@end
