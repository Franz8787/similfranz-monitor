// SimulaFranz_Monitor — server HTTP/1.1 minimale (socket BSD + GCD), compatibile iOS 6+.
// Allineato a core-api/.../LocalHTTPServer.kt (cuore Android) — back-port 04/12/2026.
// - Una richiesta per connessione (Connection: close), sufficiente per il polling.
// - Limiti: header 8 KB, body 64 KB, timeout 5 s,
//   ANDROID (storia sim 22/11): 2 MB e 30 s per POST /api/v1/archive,
//   solo iPad: 8 MB e 90 s per POST /api/v1/update (pacchetti .deb),
//   max 12 connessioni simultanee (ANDROID (sala 22/11): 8 + 4 per i flussi in diretta); oltre: 503 JSON + Retry-After: 1.
// - L'I/O gira su una coda seriale dedicata: non tocca mai il main thread. L'handler è chiamato UNO ALLA VOLTA su quella
//   coda, tranne le richieste «pesanti» (SLUsesDiskLock: archivio, registro, trend) che hanno una coda seriale loro.
// - Risposte in diretta (SLHTTPResponse.stream, «Sala»): intestazione senza Content-Length, poi il corpo gira su una coda
//   a priorità bassa, fuori dalla coda dell'HTTP; ogni scrittura ferma per 5 s chiude il flusso.

#import <Foundation/Foundation.h>

@interface SLHTTPRequest : NSObject
@property (nonatomic, copy) NSString *method;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *query;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *headers; // chiavi minuscole
@property (nonatomic, copy) NSData *body;
@property (nonatomic, copy) NSString *remoteAddress;
@end

/// ANDROID (sala 22/11): scrive un pezzo del flusso sul socket. Ritorna NO se il client non c'è più (il flusso deve finire).
typedef BOOL (^SLHTTPStreamWrite)(NSData *chunk);
/// Corpo di una risposta in diretta: chiamato UNA volta dal server, dopo l'intestazione, su una coda a priorità bassa
/// (mai la coda dell'HTTP). Il flusso finisce quando il blocco ritorna. Stessa firma di SFLiveBody (SFLiveCam.h).
typedef void (^SLHTTPStreamBody)(SLHTTPStreamWrite write);

@interface SLHTTPResponse : NSObject
@property (nonatomic) NSInteger status;
@property (nonatomic, copy) NSString *contentType;
@property (nonatomic, copy) NSData *body;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *extraHeaders;
/// ANDROID (sala 22/11): risposta in diretta senza lunghezza (MJPEG, audio PCM). nil = risposta normale.
/// Il collegamento diretto (SFPeerLink) non sa portare flussi: lì resta il corpo (vuoto).
@property (nonatomic, copy) SLHTTPStreamBody stream;
+ (instancetype)status:(NSInteger)status json:(id)object;
+ (instancetype)status:(NSInteger)status type:(NSString *)type data:(NSData *)data;
@end

typedef SLHTTPResponse *(^SLHTTPHandler)(SLHTTPRequest *request);

/// ANDROID (audit 26/11, RETE-R05): richieste che leggono o scrivono file grossi (archivio Storia Sim, registro, trend):
/// hanno una coda loro, così un archivio da 1–2 MB che si salva non ferma comandi e letture dello stato.
FOUNDATION_EXPORT BOOL SLUsesDiskLock(NSString *path);

@interface LocalHTTPServer : NSObject
@property (nonatomic, readonly) uint16_t port;
@property (nonatomic, readonly, getter=isRunning) BOOL running;

- (instancetype)initWithPort:(uint16_t)port handler:(SLHTTPHandler)handler;
- (BOOL)start:(NSError **)error;
- (void)stop;
@end
