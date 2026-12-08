// similFranz Controller — collegamento DIRETTO con similFranz Monitor (Multipeer Connectivity).
// Funziona sulla stessa rete Wi-Fi e anche senza alcuna rete (Wi-Fi e/o Bluetooth accesi sui due iPad).
// Protocollo: la stessa API JSON del monitor incapsulata in messaggi (vedi SFPeerLink.h nel progetto del Monitor):
//   richiesta {"id", "method", "path", "headers", "body"}  ->  risposta {"id", "status", "body"}
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, SFLinkState) { SFLinkIdle = 0, SFLinkConnecting, SFLinkConnected };

@interface SFLinkMonitor : NSObject
@property (nonatomic, copy) NSString *name;        // es. "Monitor iPadFranzmini"
@property (nonatomic, copy) NSString *deviceId;    // es. "monitor-01"
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *info;   // discoveryInfo completo (es. "ip", "port" se il monitor li annuncia)
@end

@interface SFLink : NSObject
- (instancetype)initWithDisplayName:(NSString *)name;
- (void)start;                                                    // comincia a cercare i monitor vicini
- (void)stop;
@property (nonatomic, readonly, copy) NSArray<SFLinkMonitor *> *monitors;   // monitor visibili ora
@property (nonatomic, readonly) SFLinkState state;
@property (nonatomic, readonly, copy) NSString *connectedName;    // monitor collegato (o in collegamento)
@property (nonatomic, readonly, copy) NSString *lastError;
@property (nonatomic, copy) void (^onChange)(void);               // main thread: elenco o stato cambiati
- (void)connectTo:(SFLinkMonitor *)monitor;
- (void)disconnect;
// Il collegamento sembra vivo ma il monitor non risponde più: lo si chiude e si riparte da una ricerca pulita.
- (void)resetAfterSilence;
// status 0 = nessuna risposta (collegamento caduto o tempo scaduto). Completion sul main thread.
- (void)request:(NSString *)method path:(NSString *)path headers:(NSDictionary *)headers body:(NSDictionary *)body
     completion:(void (^)(NSInteger status, NSDictionary *body))done;
// «Sala» (04/12/2026): flusso in diretta sul collegamento diretto. Si manda una richiesta GET normale con in più
// "stream": <nome>; un monitor che sa farlo risponde {"status":200,"body":{"stream":<nome>}} e apre un flusso Multipeer
// (startStreamWithName:<nome>) con i byte del corpo HTTP (MJPEG multipart o PCM). stream = nil se non è arrivato:
// status = quello della risposta (0 = nessuna risposta/flusso entro 5 s; 200 con body senza "stream" = monitor che non
// sa mandare flussi sul collegamento diretto). Completion sul main thread. Lo stream si apre e si chiude da chi lo usa.
- (void)openStream:(NSString *)path headers:(NSDictionary *)headers
        completion:(void (^)(NSInputStream *stream, NSInteger status, NSDictionary *body))done;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *connectedInfo;   // discoveryInfo del monitor collegato
@property (nonatomic, readonly) NSInteger sessionGen;            // cresce a ogni sessione nuova (la Sala si chiude se cambia)
@end
