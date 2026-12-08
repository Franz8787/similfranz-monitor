// similFranz Monitor — modulo FARMACI (05/12/2026). Foundation pura: testabile su macOS.
// I farmaci NON sovrascrivono i valori dell'istruttore: producono SCOSTAMENTI nel tempo (curve tipo farmacocinetica:
// latenza, salita, picco, calo) che SimulationState somma ai valori impostati solo nell'istantanea (numeri, curve, NIBP).
// Tempo = tempo clinico del cuore (simNow, fermo in pausa: SimulationState sposta i tempi con shift: alla ripresa).
// Fonti, approssimazioni e regole: INVENTARIO_porting/FARMACI.md.
#import <Foundation/Foundation.h>

// scostamenti (unità dei parametri: /min, mmHg, %)
typedef struct { double hr, sys, dia, rr, etco2, spo2; } SFDrugFx;

// contesto clinico ATTUALE (valori impostati dall'istruttore, senza farmaci)
typedef struct {
    __unsafe_unretained NSString *rhythm;    // ritmo del cuore
    __unsafe_unretained NSString *avBlock;   // none | first | mobitz1 | mobitz2 | third | ...
    BOOL pulse;                              // polso effettivo
    double hr, sys, dia, rr, etco2, spo2;
} SFDrugCtx;

extern const double kSFDrugDupWindow;   // 60 s di tempo clinico

@interface SFDrugs : NSObject
// req["source"] = "monitor" (tasto evento del dispositivo) | altro (controller/regia). Stesso bolo da fonti diverse entro
// kSFDrugDupWindow s = una sola somministrazione: ritorna {id, duplicate: YES, text} senza aggiungere nulla.
// Somministra (o, per un'infusione già in corso, TITOLA). req: {drug, dose, route?, response?}.
// Ritorna {id, text (voce del registro), titrated} oppure nil con *error.
- (NSDictionary *)give:(NSDictionary *)req at:(double)now ctx:(SFDrugCtx)ctx error:(NSString **)error;
// Interrompe: infusione = stop (l'effetto si esaurisce con l'emivita); bolo = l'istruttore annulla l'effetto (sfuma in 20 s).
// id < 0 = tutti. Ritorna i testi per il registro (vuoto se non c'era niente).
- (NSArray<NSString *> *)stop:(NSInteger)doseId at:(double)now;
- (void)clear;
- (NSInteger)givenCount:(NSString *)drug;   // somministrazioni vere (doppioni esclusi) dall'ultimo clear
- (void)shift:(double)d;                     // ripresa dopo una pausa lunga d secondi
- (BOOL)isEmpty;
- (NSUInteger)mutation;                      // cresce a ogni cambio (cache)
// scostamento totale (combinazioni comprese: saturazione dell'atropina, antagonismo del naloxone, tetti dei pressori)
- (SFDrugFx)effectAt:(double)now ctx:(SFDrugCtx)ctx;
// eventi maturati (una volta sola): [{kind: convert|note, to?, text, drug}] — convert = il cuore cambia ritmo
- (NSArray<NSDictionary *> *)dueEventsAt:(double)now ctx:(SFDrugCtx)ctx;
// per lo stato: {active:[...], effect:{...}}; toglie le dosi esaurite
- (NSDictionary *)stateAt:(double)now ctx:(SFDrugCtx)ctx;
@end

// Valori EFFETTIVI = impostati + scostamenti, con i limiti di buon senso (FC 30–190, PAs 45–230, FR ≥ 4, SpO2 ≥ 50…;
// un valore impostato già fuori da questi limiti non viene spinto oltre). Senza polso: valori impostati invariati.
SFDrugFx SFDrugEffective(SFDrugCtx c, SFDrugFx fx);

@interface SFDrugs (Catalog)
// Catalogo per i controller: [{id, name, group, kind (bolus|infusion), doses:[{id,label}], routes:[{id,label}],
//  responses:[{id,label,hint}], default_dose, default_route, default_response, note}]
+ (NSArray<NSDictionary *> *)catalog;
+ (NSDictionary *)catalogEntry:(NSString *)drugId;
@end
