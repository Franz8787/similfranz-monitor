// Portato da core-tests/src/main/kotlin/it/simulafranz/coretests/Support.kt (cuore Android) — back-port 04/12/2026
// Parte comune dei test: contatore CHECK, orologio iniettato gNow, funzioni di aiuto (NewState, Cmd, Sensor, RunNibp, Tick,
// Req, J, CReq, SCJ, TempDir, RhythmNow…). Nomi come Support.kt; BOOL/INT/LONG/DBL del Kotlin qui sono BOOLV/INTV/LONGV/DBLV
// (BOOL è un tipo ObjC). Il messaggio di CHECK è un formato NSString (@"…", argomenti), calcolato solo se il controllo fallisce.
#import <Foundation/Foundation.h>
#import "SimulationState.h"
#import "LocalHTTPServer.h"

extern int gPass, gFail;
extern const char *gTest;          // funzione di test in corso
extern NSTimeInterval gNow;

void SFCheckFail(const char *file, int line, NSString *msg);
#define CHECK(cond, ...) do { if (cond) { gPass++; } else { SFCheckFail(__FILE__, __LINE__, [NSString stringWithFormat:__VA_ARGS__]); } } while (0)
#define F(...) [NSString stringWithFormat:__VA_ARGS__]

// monitoraggio base collegato (ECG, SpO2, NIBP): premessa di molti test
void BaseSensors(SimulationState *s);
SimulationState *NewStateRaw(void);
SimulationState *NewState(void);
void Reset(SimulationState *s);
// Cmd(s, c, v, &err): v nil = senza "value"; err può essere NULL. YES = applicato (Kotlin: Ok(...)).
BOOL Cmd(SimulationState *s, NSString *c, id v, NSString **err);
BOOL Apply(SimulationState *s, NSDictionary *d, NSString **err);     // s.applyCommand(d) del Kotlin
BOOL Sensor(SimulationState *s, NSString *name, BOOL on);
void RunNibp(SimulationState *s);
void Tick(SimulationState *s, double sec);
// ANDROID (transizioni ritmo 22/11): cambio di ritmo DI COLPO ("onset": "immediate")
BOOL RhythmNow(SimulationState *s, id r, NSString **err);
// TestsDifetti2211.kt: PS(s, sec = 7.0) = Tick e ritorna YES (pausa e primi complessi dopo una scarica, EF-04)
BOOL PS(SimulationState *s, double sec);

// --- dizionari "alla NSDictionary": un messaggio a nil vale nil / 0 / NO ---
id G(id d, NSString *key);          // d[key] se d è un dizionario (NSNull -> nil), altrimenti nil
id AT(id a, NSInteger i);           // a[i] se a è un array e i è nel range, altrimenti nil
BOOL HAS(id d, NSString *key);      // la chiave c'è (anche con NSNull)
BOOL ISNULL(id d, NSString *key);   // la chiave c'è e vale NSNull
BOOL BOOLV(id v);
NSInteger INTV(id v);
long long LONGV(id v);
double DBLV(id v);
NSInteger COUNT(id v);
NSInteger LEN(id v);
NSString *STR(id v);
BOOL HASSTR(id v, NSString *needle);     // [v containsString:] (NO se nil)
BOOL HASOBJ(id v, id o);                 // [v containsObject:]
NSString *JOIN(id list, NSString *sep);  // joinToString
BOOL EQ(id a, id b);                     // a == b del Kotlin (nil == nil)
#define IN(x, a, b) ((x) >= (a) && (x) <= (b))   // x in a..b

// --- HTTP ---
SLHTTPRequest *Req(NSString *m, NSString *p, NSString *token, NSString *body);
NSDictionary *J(SLHTTPResponse *r);
// richiesta di un controller con identità (header X-SimulaFranz-Client*) da un certo indirizzo
SLHTTPRequest *CReq(NSString *m, NSString *p, NSString *body, NSString *cid, NSString *name, NSString *remote);
// aggiunge/sostituisce un header (chiave minuscola) in una richiesta
void HDR(SLHTTPRequest *r, NSString *k, NSString *v);
NSDictionary *SCJ(NSString *json);
NSString *JSONSTR(id obj);
// cartella temporanea pulita (tolta prima di cominciare)
NSString *TempDir(NSString *name);

// esecuzione di una suite (eccezione = fallimento, come run() di RunTests.kt)
void RunTest(const char *name, void (*fn)(void));
