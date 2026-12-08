// similFranz Controller — stato dell'app: collegamento, PIN, stato del paziente letto dal monitor, comandi, scenari.
// 0.4.0 (04/12/2026): allineato al controller Android (coda dei comandi con identificativo, ricollegamento con la regia a
// schermo, ora del controller al monitor, istantanea di FINE SCENARIO per il debriefing scollegato, azzeramento in sospeso,
// trend a passo 60 s, tablet del monitor, Storia Sim). Collegamento: resta Multipeer + PIN (niente associazione rapida).
#import <Foundation/Foundation.h>
#import "SFLink.h"
@class CtlStoria;

typedef NS_ENUM(NSInteger, CtlStage) {
    CtlStageSearching = 0,   // nessun monitor collegato: elenco dei monitor vicini
    CtlStageConnecting,      // invito in corso
    CtlStageNeedPin,         // collegato, manca il PIN (o è sbagliato)
    CtlStageReady            // collegato e autorizzato: si comanda
};

// cartella dei dati dell'app (istantanea di fine, Storia Sim, PDF): ~/Library/SimilFranz_Controller
NSString *CtlDataDir(void);
// aiuti per i valori JSON
static inline NSDictionary *CtlDict(id v) { return [v isKindOfClass:[NSDictionary class]] ? v : nil; }
static inline NSArray *CtlArr(id v) { return [v isKindOfClass:[NSArray class]] ? v : nil; }
static inline NSString *CtlStr(id v) { return [v isKindOfClass:[NSString class]] ? v : nil; }
static inline NSNumber *CtlNum(id v) { return [v isKindOfClass:[NSNumber class]] ? v : nil; }
static inline BOOL CtlTrue(id v) { return [v isKindOfClass:[NSNumber class]] && [v boolValue]; }

extern const double kReconnectGrace;      // per quanto la regia resta a schermo («Ricollegamento…») dopo una caduta

@interface CtlModel : NSObject
@property (nonatomic, readonly) SFLink *link;
@property (nonatomic, readonly) CtlStage stage;
@property (nonatomic, readonly, copy) NSString *pinError;            // "PIN non valido", "troppi tentativi…"
@property (nonatomic, readonly, copy) NSString *monitorName;
@property (nonatomic, readonly, copy) NSDictionary *state;           // ultimo stato del paziente (API /state), nil se mai letto
@property (nonatomic, readonly, copy) NSDictionary *controller;      // {active, name, mine, transport}
@property (nonatomic, readonly, copy) NSDictionary *scenario;        // conduzione in corso {active, phase, ...}
@property (nonatomic, readonly, copy) NSArray<NSDictionary *> *scenarios;
@property (nonatomic, readonly) BOOL mine;                           // questo controller sta comandando
@property (nonatomic, readonly, copy) NSString *lastMessage;         // esito dell'ultimo comando (errore leggibile) o nil
@property (nonatomic, readonly) double lastMessageAt;
@property (nonatomic, copy) void (^onUpdate)(void);                  // main thread: qualcosa è cambiato
// sola osservazione (due facilitatori): se observing() è vero i comandi non partono e si chiama onBlocked (le voci del registro sì)
@property (nonatomic, copy) BOOL (^observing)(void);
@property (nonatomic, copy) void (^onBlocked)(void);
// messaggi per l'istruttore nati nel modello (azzeramento al rientro, batteria del monitor…)
@property (nonatomic, copy) void (^onNotice)(NSString *text);
- (void)notice:(NSString *)text;

- (void)start;
- (void)suspend;                       // app in background
- (void)connect:(SFLinkMonitor *)m;
- (void)forgetMonitor;                 // scollega e non ricollegarti da solo
- (void)submitPin:(NSString *)pin;
- (void)takeControl;

// ricollegamento dopo una caduta: la regia resta a schermo (velata) con «Ricollegamento…»
@property (nonatomic, readonly) double reconnectSince;
@property (nonatomic, readonly) BOOL reconnecting;
@property (nonatomic, readonly) BOOL awayOK;                         // istantanea di fine o azzeramento in sospeso: il ricollegamento non scade
// coda dei comandi: partono in ordine, con identificativo (il monitor non li esegue due volte); dopo 15 s = NON ARRIVATO
@property (nonatomic, readonly) NSInteger queued;
@property (nonatomic, readonly, copy) NSArray<NSString *> *lost;     // comandi non arrivati (ultimi 6)
@property (nonatomic, readonly) double lostAt;
- (void)clearLost;
@property (nonatomic, readonly) BOOL linkSlow;
@property (nonatomic, readonly) double pollRtt;                     // tempo medio di risposta delle letture (s), 0 = non misurato                       // il collegamento fatica (letture senza risposta o lente)
@property (nonatomic, readonly, copy) NSDictionary *monitorTablet;   // {battery, charging, volume} del tablet monitor, nil se non detto

- (void)command:(NSString *)name value:(id)value;
- (void)command:(NSString *)name value:(id)value done:(void (^)(BOOL ok, NSString *error))done;
- (void)command:(NSString *)name value:(id)value extra:(NSDictionary *)extra done:(void (^)(BOOL ok, NSString *error))done;
- (void)startNibp;
- (void)startNibp:(void (^)(BOOL ok, NSString *error))done;
- (void)refreshScenarios;
// richiesta qualsiasi all'API del monitor con le credenziali (archivio Storia Sim, trend…). Senza collegamento: status 0 subito.
- (void)api:(NSString *)method path:(NSString *)path body:(NSDictionary *)body done:(void (^)(NSInteger status, NSDictionary *b))done;
- (NSDictionary *)liveHeaders;                                       // credenziali per i flussi della «Sala»

// Registro della sessione (tenuto sul monitor, condiviso con la web app): voci e riepilogo per il debriefing
@property (nonatomic, readonly, copy) NSArray<NSDictionary *> *log;      // {i, t, w, k, text, tag?, by?, source?}
@property (nonatomic, readonly, copy) NSDictionary *logSummary;
@property (nonatomic, readonly) BOOL logAvailable;                       // NO con un monitor vecchio, senza registro
- (void)logAdd:(NSString *)kind text:(NSString *)text tag:(NSString *)tag;
// tapClock = tempo di scenario al tocco (se la voce arriva in ritardo finisce nel testo); done(YES) solo se il monitor l'ha scritta
- (void)logAdd:(NSString *)kind text:(NSString *)text tag:(NSString *)tag tapClock:(NSInteger)tapClock done:(void (^)(BOOL ok, NSString *error))done;
- (void)logClear:(void (^)(BOOL ok, NSString *error))done;
// Sessioni del registro (una per simulazione): elenco, sessione corrente, lettura di una sessione passata, sessione nuova
@property (nonatomic, readonly, copy) NSArray<NSDictionary *> *logSessions;     // {id, title, w, entries, duration_s, current}
@property (nonatomic, readonly) NSInteger logSession;
- (void)loadSession:(NSInteger)sid done:(void (^)(NSArray<NSDictionary *> *entries, NSDictionary *summary))done;
- (void)newSession:(NSString *)title;

// Ora: il controller manda la sua ora al monitor (set_wall_clock); con un monitor vecchio si stima lo scarto dal registro
@property (nonatomic, readonly) BOOL wallClockSynced;
@property (nonatomic, readonly) BOOL controllerClockWrong;               // orologio di questo iPad prima del 2025
@property (nonatomic, readonly) NSNumber *clockOffset;                   // secondi da sommare a un'ora del monitor; nil = non stimato
- (NSNumber *)wallOf:(id)w;                                              // ora vera (epoch, s) di un'ora scritta dal monitor
- (void)sendWallClock:(BOOL)force;
// FINE SCENARIO
@property (nonatomic, copy) NSDictionary *endMark;                       // {t, w, session} al tocco di FINE SCENARIO
- (void)markEnd;
@property (nonatomic, readonly) NSMutableDictionary *endSnap;            // istantanea di fine (file), nil se nessuna
@property (nonatomic, readonly) NSInteger endSnapRev;
@property (nonatomic, readonly, copy) NSDictionary *resetPending;
- (void)takeEndSnapshot;
- (void)noteEndConfirmed;
- (void)clearEndSnap;
- (void)requestReset:(BOOL)saved;                                       // «Salva in Storia Sim» / «Non salvare»
- (void)kickReset;
- (NSString *)layoutNameNow;
// trend del monitor a passo 60 s (letto ogni minuto a scenario avviato)
@property (nonatomic, readonly, copy) NSArray<NSDictionary *> *trendCache;
- (void)loadTrend60:(void (^)(NSArray<NSDictionary *> *rows))done;
// Storia Sim (bozza del debriefing, simulazioni salvate, archivio sul monitor)
@property (nonatomic, readonly) CtlStoria *storia;
// verifiche da Mac (fake?v=<JSON>): valori sovrapposti allo stato del monitor
- (void)applyDebugOverlay:(NSDictionary *)o;

// Aggiornamento dell'app dal monitor (che lo ha ricevuto dal computer, regia web): versione disponibile o nil;
// installUpdate scarica il pacchetto a pezzi dal collegamento diretto e lo installa (l'app si chiude e si riapre).
@property (nonatomic, readonly, copy) NSString *updateVersion;
@property (nonatomic, readonly) double updateProgress;             // 0…1 durante lo scaricamento, -1 fermo
- (void)installUpdate:(void (^)(NSString *error))done;
// action: save | delete | start | goto | next | stop
- (void)scenarioAction:(NSDictionary *)body done:(void (^)(BOOL ok, NSString *error, NSDictionary *resp))done;
@end

// nome di un ritmo (in CtlViewController.m)
NSString *CtlRhythmName(NSString *r);
