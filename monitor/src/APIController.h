// SimulaFranz_Monitor — API JSON v1 + SimulaFranz_Controller Web (servita dall'app iPad).
// Allineato a core-api/src/main/kotlin/it/simulafranz/core/APIController.kt (cuore Android) — back-port 04/12/2026.
// Foundation pura: testabile su macOS con un SimulationState reale.
// Solo iPad (non nel Kotlin): /api/v1/update* (SFUpdate, edizioni). Non portati: /api/v1/pair (Wi-Fi Direct), 118.

#import <Foundation/Foundation.h>
#import "LocalHTTPServer.h"
@class SimulationState, SFControl, SFScenarioStore, SFSessionLog, SFArchive;

/// ANDROID (sala 22/11): gestore della «Sala» in diretta. kind = "video" | "audio" | "status" (parte dopo /api/v1/live/),
/// query = parte dopo «?» ("" se manca); allowed() dice, durante il flusso, se chi guarda comanda ancora (NO = chiudere).
/// Ritorna una risposta normale o in diretta (SLHTTPResponse.stream). Chiamato sulla coda dell'HTTP dopo PIN e posto di comando.
typedef SLHTTPResponse *(^SLLiveHandler)(NSString *kind, NSString *query, BOOL (^allowed)(void));

@interface APIController : NSObject

// pinProvider: PIN/token attuale (letto a ogni richiesta, quindi modificabile a caldo)
// staticFiles: nome file -> contenuto (whitelist; nessun accesso al filesystem dal path). Anche "thumbs/<id>.png".
- (instancetype)initWithState:(SimulationState *)state
                  pinProvider:(NSString *(^)(void))pinProvider
                  staticFiles:(NSDictionary<NSString *, NSData *> *)staticFiles;

- (SLHTTPResponse *)handle:(SLHTTPRequest *)request;

// Parametri anti-forza-bruta (per IP): dopo maxFailures errori in failureWindow s,
// blocco per lockoutSeconds.
@property (nonatomic) NSUInteger maxFailures;        // default 5
@property (nonatomic) NSTimeInterval failureWindow;  // default 60
@property (nonatomic) NSTimeInterval lockoutSeconds; // default 30
@property (nonatomic, copy) NSTimeInterval (^clock)(void);

// Un solo controller alla volta (vedi SFControl.h): chi comanda, presa di controllo, rilascio.
@property (nonatomic, readonly) SFControl *control;

// Scenari a fasi salvati sul monitor (vedi SFScenarioStore.h). nil = endpoint /api/v1/scenarios non disponibile.
@property (nonatomic, strong) SFScenarioStore *scenarios;

// Registro della sessione per il debriefing (vedi SFSessionLog.h). nil = endpoint /api/v1/log non disponibile.
@property (nonatomic, strong) SFSessionLog *sessionLog;

// ANDROID (storia sim 22/11): «Storia Sim», simulazioni salvate (vedi SFArchive.h). nil = endpoint /api/v1/archive non disponibile.
@property (nonatomic, strong) SFArchive *archive;

// ANDROID (dispositivi 29/11): stato del TABLET su cui gira il monitor, per la striscia «Dispositivi» del controller:
// {battery: 0…100, charging: BOOL, volume: 0…100}. Non c'entra con la batteria SIMULATA del dispositivo (malfunzionamenti).
// nil (o blocco che ritorna nil) = non disponibile: il campo "tablet" delle risposte di stato resta null.
// Chiamato sulla coda dell'HTTP: il blocco deve essere veloce e non toccare la UI (leggere valori già pronti).
@property (nonatomic, copy) NSDictionary *(^tabletInfo)(void);
/// Alias di tabletInfo (stesso blocco).
@property (nonatomic, copy) NSDictionary *(^tabletInfoProvider)(void);
// 05/12 (regia web v6): nome del monitor («similFranz Monitor 1», Impostazioni › Nome) per la barra di stato della regia web,
// nel campo "name" di /api/v1/health. nil = campo vuoto (la regia scrive «Monitor N» dal device_id).
@property (nonatomic, copy) NSString *(^monitorName)(void);

// ANDROID (sala 22/11): fotocamera frontale e microfono del monitor in diretta per il controller che comanda (vedi SFLiveCam).
// nil = funzione assente (404). Niente viene salvato. Collegamento tipico nell'app:
//   api.liveHandler = ^SLHTTPResponse *(NSString *kind, NSString *query, BOOL (^allowed)(void)) {
//       SFLiveBody body = nil;
//       SLHTTPResponse *r = [[SFLiveCam shared] responseForKind:kind query:query allowed:allowed body:&body];
//       r.stream = body; return r; };
@property (nonatomic, copy) SLLiveHandler liveHandler;

// Aggiornamenti senza computer (vedi SFUpdate.h) — SOLO iPad. Il telefono (console web) porta al monitor i pacchetti nuovi:
// quello del monitor viene installato, quelli di Controller e Pocket restano qui e i controller se li fanno passare
// dal collegamento diretto (/api/v1/update/chunk). nil = cartella non impostata: aggiornamenti non disponibili.
@property (nonatomic, copy) NSString *packagesDir;
@property (nonatomic, copy) NSString *updateRepo;          // "utente/repository" delle versioni pubbliche ("" = versione privata: niente ricerca)
@property (nonatomic, copy) NSString *appVersion;          // anche "version" di /api/v1/health (nil = versione del bundle)
@property (nonatomic, copy) NSString *edition;             // "pubblica" | "privata" (layout aggiuntivi: accetta solo pacchetti privati del monitor)
// 05/12/2026 aggiornamento con un clic (SFNetUpdate.h): il monitor che scarica da GitHub passa qui i pacchetti (come la regia web);
// un controller con internet li porta a pezzi con POST /api/v1/update/upload. Il monitor non si installa con uno scenario avviato.
- (SLHTTPResponse *)acceptPackage:(NSData *)deb;
- (NSDictionary<NSString *, NSString *> *)storedPackages;
- (BOOL)scenarioRunning;
// Test: sostituisce l'installazione vera del monitor (ritorna la versione o nil + errore)
@property (nonatomic, copy) NSString *(^installHandler)(NSData *deb, NSString **error);

@end
