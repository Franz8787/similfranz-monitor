// similFranz — aggiornamento con un clic da GitHub (05/12/2026). STESSO FILE in Monitor e Controller (e Pocket).
// Foundation + CommonCrypto: la logica (manifest, canale, versioni, spazio) è provata su Mac in tests/TestsAggiornamenti.m.
//
// FONTE: l'ultima Release del repository dell'edizione (api.github.com/repos/<repo>/releases/latest). Alla Release sono
// allegati i .deb e «latest.json» (scritto da scripts/prepara-release.sh o dal workflow), con per ogni app:
//   {"schema":1, "edition":"pubblica"|"privata", "release":"0.16.0", "apps": {"monitor": {"package", "version", "file",
//    "url", "sha256", "size", "min_ios", "notes"}, "controller": {…}, "pocket": {…}}}
// Si scarica tutto dall'API (asset con Accept: application/octet-stream): la stessa strada vale per la repository
// pubblica (senza chiave) e per quella PRIVATA dell'utente (chiave di sola lettura inserita sul dispositivo).
// Provato su iPad mini 1 con iOS 9.3.5/9.3.6: NSURLSession raggiunge api.github.com, github.com,
// release-assets/objects/raw.githubusercontent.com e *.github.io (TLS 1.2, ATS di serie).
//
// EDIZIONI: l'edizione è scritta nel pacchetto (Info.plist SFEdition + campo X-SimilFranz-Edizione del .deb).
// La pubblica legge SOLO la repository pubblica e non manda mai la chiave; la privata legge SOLO la sua repository privata.
// Il manifest deve dichiarare la stessa edizione e il .deb del monitor deve avere la stessa edizione: le due non si incrociano.
//
// PROVE: compilando con SF_UPDATE_TEST_URL="http://<mac>:<porta>" (scripts/build.sh, mai in prepara-release.sh) l'API
// è quella del server finto tests/finto-github.py. Nella build normale quel codice non esiste.
#import <Foundation/Foundation.h>

@interface SFNetUpdate : NSObject
// --- logica pura (test su Mac) ---
+ (NSString *)sha256Hex:(NSData *)data;
+ (NSString *)apiBase;                                    // https://api.github.com (o il server di prova)
+ (BOOL)isTestBuild;
+ (BOOL)allowedURL:(NSURL *)url;                          // solo HTTPS verso GitHub (o il server di prova nelle build di prova)
+ (BOOL)validRepo:(NSString *)repo;                       // "utente/repository"
// Canale dell'edizione: richiesta di /releases/latest (con la chiave SOLO per la privata) o nil + errore leggibile
+ (NSMutableURLRequest *)latestRequestForRepo:(NSString *)repo edition:(NSString *)edition token:(NSString *)token error:(NSString **)error;
// latest.json controllato (schema, edizione, campi di ogni app) o nil + errore
+ (NSDictionary *)parseManifest:(NSData *)json error:(NSString **)error;
// Voce del manifest da installare per l'app ("monitor", "controller", "pocket"), o nil con il motivo
+ (NSDictionary *)offerIn:(NSDictionary *)manifest app:(NSString *)app edition:(NSString *)edition installed:(NSString *)installed
                      ios:(NSString *)ios reason:(NSString **)reason;
// Pacchetto scaricato: dimensione, SHA-256, nome, architettura, versione e edizione. nil = va bene, altrimenti l'errore
+ (NSString *)checkDeb:(NSData *)deb entry:(NSDictionary *)entry edition:(NSString *)edition installed:(NSString *)installed;
// Spazio: nil = basta, altrimenti l'errore (byte liberi su / e su /var)
+ (NSString *)spaceProblemForDebSize:(long long)size freeRoot:(long long)freeRoot freeVar:(long long)freeVar;
+ (long long)freeBytesAt:(NSString *)path;
// Controllo automatico: al massimo uno al giorno (giorno di calendario), mai con uno scenario avviato
+ (BOOL)shouldAutoCheckLast:(NSDate *)last now:(NSDate *)now scenarioRunning:(BOOL)running;
// testo breve per un errore di rete
+ (NSString *)describeNetworkError:(NSError *)error;
// app nota: "monitor"/"controller"/"pocket" -> pacchetto
+ (NSString *)packageForApp:(NSString *)app;

// --- sul dispositivo ---
+ (NSString *)savedToken;                                  // chiave della repository privata (file 0600 nella Library dell'app)
+ (void)saveToken:(NSString *)token;                       // nil o "" = cancella
+ (NSDate *)lastCheck;
+ (void)setLastCheck:(NSDate *)date;
// L'app è partita bene: dopo `delay` secondi scrive similfranz-avvio-<app>.ok con la sua versione (l'aiutante lo aspetta)
+ (void)confirmStartupForApp:(NSString *)shortName version:(NSString *)version after:(NSTimeInterval)delay;
// Esito dell'ultimo aggiornamento scritto dall'aiutante, una volta sola (poi nil)
+ (NSString *)takeOutcomeForApp:(NSString *)shortName;
+ (NSString *)iosVersion;
@end

// Scaricamento dall'ultima Release (main thread). Un oggetto per controllo.
@interface SFNetUpdater : NSObject
- (instancetype)initWithRepo:(NSString *)repo edition:(NSString *)edition token:(NSString *)token;
@property (nonatomic, readonly, copy) NSString *repo, *edition;
@property (nonatomic, readonly, copy) NSDictionary *manifest;         // dopo fetchManifest riuscito
- (void)fetchManifest:(void (^)(NSDictionary *manifest, NSString *error))done;
// Scarica la voce del manifest (prima fetchManifest), controlla tutto (checkDeb) e ritorna il pacchetto
- (void)download:(NSDictionary *)entry installed:(NSString *)installed progress:(void (^)(double fraction))progress
            done:(void (^)(NSData *deb, NSString *error))done;
- (void)cancel;
@end
