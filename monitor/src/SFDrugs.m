// similFranz Monitor — modulo FARMACI (05/12/2026). Vedi SFDrugs.h e INVENTARIO_porting/FARMACI.md (fonti, approssimazioni).
// Ogni dose ha una curva nel tempo clinico x = secondi dalla somministrazione:
//   BOLO:      latenza T0 → salita (smoothstep) fino al picco T1 → plateau fino a T2 → calo fino a T3 → finito.
//   INFUSIONE: livello che va verso la velocità impostata (primo ordine, tau di salita / di discesa) dopo una latenza;
//              ogni titolazione è un nuovo gradino; lo stop è un gradino a 0 (l'effetto si esaurisce con l'emivita).
// L'intensità (0..1 per i boli, µg/kg/min o µg/min «efficaci» per le infusioni) moltiplica gli effetti del farmaco,
// che dipendono dal contesto attuale (ritmo, blocco AV, polso, valori impostati). I numeri sono parametri del simulatore
// (approssimazioni dichiarate in FARMACI.md), non dati di un paziente reale.
#import "SFDrugs.h"

#pragma mark - Curve

static double SS(double u) { u = u < 0 ? 0 : (u > 1 ? 1 : u); return u * u * (3 - 2 * u); }
static double Bolus(double x, const double T[4]) {
    if (x < T[0]) return 0;
    if (x < T[1]) return SS((x - T[0]) / MAX(1e-6, T[1] - T[0]));
    if (x < T[2]) return 1;
    if (x < T[3]) return 1 - SS((x - T[2]) / MAX(1e-6, T[3] - T[2]));
    return 0;
}
static double Clamp(double v, double lo, double hi) { return v < lo ? lo : (v > hi ? hi : v); }

#pragma mark - Contesto

typedef enum { RC_NONE, RC_SINUS, RC_AF, RC_FLUTTER, RC_SVT, RC_VTP, RC_TDP, RC_OTHER } SFRc;
static SFRc RClass(SFDrugCtx c) {
    NSString *r = c.rhythm ?: @"";
    if ([r rangeOfString:@"torsad"].location != NSNotFound) return RC_TDP;      // ritmo dell'altro modulo (anche senza polso)
    if (!c.pulse) return RC_NONE;
    if ([r hasPrefix:@"sinus"]) return RC_SINUS;
    if ([r isEqualToString:@"afib"]) return RC_AF;
    if ([r rangeOfString:@"flutter"].location != NSNotFound) return RC_FLUTTER;
    if ([r rangeOfString:@"svt"].location != NSNotFound || [r rangeOfString:@"tpsv"].location != NSNotFound) return RC_SVT;
    if ([r isEqualToString:@"vt_pulse"]) return RC_VTP;
    return RC_OTHER;
}
static BOOL AvAdvanced(SFDrugCtx c) { NSString *b = c.avBlock ?: @"none"; return [b isEqualToString:@"third"] || [b isEqualToString:@"mobitz2"] || [b hasPrefix:@"2_1"] || [b hasPrefix:@"high"]; }

#pragma mark - Catalogo

static NSDictionary *D(NSString *i, NSString *l) { return @{@"id": i, @"label": l}; }
static NSDictionary *R(NSString *i, NSString *l, NSString *h) { return @{@"id": i, @"label": l, @"hint": h}; }

@implementation SFDrugs (Catalog)

+ (NSArray<NSDictionary *> *)catalog {
    static NSArray *c; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *ev = @[D(@"ev", @"EV")], *evio = @[D(@"ev", @"EV/IO")];
        NSArray *opi = @[R(@"standard", @"Standard", @"depressione respiratoria lieve-moderata"), R(@"grave", @"Grave", @"depressione respiratoria marcata, SpO₂ in calo")];
        NSArray *inf = @[R(@"responder", @"Risponde", @"effetto pieno"), R(@"refrattario", @"Refrattario", @"circa un terzo dell'effetto")];
        c = @[
          @{@"id": @"atropina", @"name": @"Atropina", @"group": @"Bradicardia", @"kind": @"bolus", @"doses": @[D(@"0.5", @"0,5 mg"), D(@"1", @"1 mg")], @"routes": ev,
            @"responses": @[R(@"responder", @"Risponde", @"dipende dal ritmo: pieno nel ritmo sinusale"), R(@"non_responder", @"Non risponde", @"cuore denervato / blocco infranodale")],
            @"default_dose": @"0.5", @"default_route": @"ev", @"default_response": @"responder", @"note": @"ripetibile ogni 3–5 min, massimo 3 mg"},
          @{@"id": @"amiodarone", @"name": @"Amiodarone", @"group": @"Antiaritmici", @"kind": @"bolus", @"doses": @[D(@"150", @"150 mg"), D(@"300", @"300 mg")], @"routes": evio,
            @"responses": @[R(@"rate", @"Solo frequenza", @"rallenta la risposta ventricolare"), R(@"converte", @"Converte", @"ritmo sinusale dopo 10–15 min (accelerato)")],
            @"default_dose": @"300", @"default_route": @"ev", @"default_response": @"rate", @"note": @"in arresto: 300 mg dopo la 3ª scarica, 150 mg dopo la 5ª"},
          @{@"id": @"metoprololo", @"name": @"Metoprololo", @"group": @"Antiaritmici", @"kind": @"bolus", @"doses": @[D(@"2.5", @"2,5 mg"), D(@"5", @"5 mg")], @"routes": ev,
            @"responses": @[R(@"responder", @"Risponde", @"effetto atteso")], @"default_dose": @"5", @"default_route": @"ev", @"default_response": @"responder", @"note": @"fino a 3 dosi (15 mg)"},
          @{@"id": @"magnesio", @"name": @"Magnesio solfato", @"group": @"Antiaritmici", @"kind": @"bolus", @"doses": @[D(@"2", @"2 g")], @"routes": ev,
            @"responses": @[R(@"termina", @"Sopprime la torsione", @"in 1–5 min"), R(@"non_termina", @"Non la sopprime", @"serve un 2° bolo o la scarica")],
            @"default_dose": @"2", @"default_route": @"ev", @"default_response": @"termina", @"note": @"torsione di punta"},
          @{@"id": @"liquidi", @"name": @"Bolo di liquidi", @"group": @"Circolo", @"kind": @"bolus", @"doses": @[D(@"250", @"250 mL"), D(@"500", @"500 mL")], @"routes": ev,
            @"responses": @[R(@"responder", @"Responder", @"PA su, FC giù"), R(@"non_responder", @"Non responder", @"nessun effetto"),
                            R(@"sovraccarico", @"Sovraccarico", @"shock cardiogeno: SpO₂ giù, FR su")],
            @"default_dose": @"500", @"default_route": @"ev", @"default_response": @"responder", @"note": @"cristalloidi in 10–15 min"},
          @{@"id": @"noradrenalina", @"name": @"Noradrenalina", @"group": @"Circolo", @"kind": @"infusion", @"unit": @"µg/kg/min",
            @"doses": @[D(@"0.05", @"0,05"), D(@"0.1", @"0,1"), D(@"0.2", @"0,2"), D(@"0.3", @"0,3"), D(@"0.5", @"0,5")], @"routes": ev, @"responses": inf,
            @"default_dose": @"0.1", @"default_route": @"ev", @"default_response": @"responder", @"note": @"titolabile; lo stop è graduale"},
          @{@"id": @"adrenalina_inf", @"name": @"Adrenalina in infusione", @"group": @"Circolo", @"kind": @"infusion", @"unit": @"µg/kg/min",
            @"doses": @[D(@"0.02", @"0,02"), D(@"0.05", @"0,05"), D(@"0.1", @"0,1"), D(@"0.2", @"0,2"), D(@"0.3", @"0,3")], @"routes": ev, @"responses": inf,
            @"default_dose": @"0.05", @"default_route": @"ev", @"default_response": @"responder", @"note": @"titolabile; lo stop è graduale"},
          @{@"id": @"nitroglicerina", @"name": @"Nitroglicerina", @"group": @"Circolo", @"kind": @"bolus", @"doses": @[D(@"0.4", @"0,4 mg")], @"routes": @[D(@"sl", @"SL")],
            @"responses": @[R(@"normale", @"Normale", @"PA giù, FC riflessa"), R(@"marcata", @"Ipotensione marcata", @"dipendenza dal precarico")],
            @"default_dose": @"0.4", @"default_route": @"sl", @"default_response": @"normale", @"note": @"ripetibile ogni 5 min"},
          @{@"id": @"nitroglicerina_inf", @"name": @"Nitroglicerina in infusione", @"group": @"Circolo", @"kind": @"infusion", @"unit": @"µg/min",
            @"doses": @[D(@"10", @"10"), D(@"20", @"20"), D(@"50", @"50"), D(@"100", @"100"), D(@"200", @"200")], @"routes": ev,
            @"responses": @[R(@"normale", @"Normale", @"PA giù, FC riflessa"), R(@"marcata", @"Ipotensione marcata", @"dipendenza dal precarico")],
            @"default_dose": @"20", @"default_route": @"ev", @"default_response": @"normale", @"note": @"titolabile; lo stop è rapido"},
          @{@"id": @"adrenalina", @"name": @"Adrenalina", @"group": @"Arresto", @"kind": @"bolus", @"doses": @[D(@"1", @"1 mg")], @"routes": evio,
            @"responses": @[R(@"standard", @"Standard", @"in arresto: tempi critici")], @"default_dose": @"1", @"default_route": @"ev", @"default_response": @"standard",
            @"note": @"ogni 3–5 min in arresto"},
          @{@"id": @"morfina", @"name": @"Morfina", @"group": @"Sedazione", @"kind": @"bolus", @"doses": @[D(@"2", @"2 mg"), D(@"5", @"5 mg"), D(@"10", @"10 mg")], @"routes": ev,
            @"responses": opi, @"default_dose": @"5", @"default_route": @"ev", @"default_response": @"standard", @"note": @"oppioide: il naloxone lo antagonizza"},
          @{@"id": @"fentanyl", @"name": @"Fentanyl", @"group": @"Sedazione", @"kind": @"bolus", @"doses": @[D(@"50", @"50 µg"), D(@"100", @"100 µg"), D(@"200", @"200 µg")], @"routes": ev,
            @"responses": opi, @"default_dose": @"100", @"default_route": @"ev", @"default_response": @"standard", @"note": @"oppioide: il naloxone lo antagonizza"},
          @{@"id": @"midazolam", @"name": @"Midazolam", @"group": @"Sedazione", @"kind": @"bolus", @"doses": @[D(@"1", @"1 mg"), D(@"2", @"2 mg"), D(@"5", @"5 mg")], @"routes": ev,
            @"responses": opi, @"default_dose": @"2", @"default_route": @"ev", @"default_response": @"standard", @"note": @"il naloxone non lo antagonizza"},
          @{@"id": @"propofol", @"name": @"Propofol", @"group": @"Sedazione", @"kind": @"bolus", @"doses": @[D(@"0.5", @"0,5 mg/kg"), D(@"1", @"1 mg/kg"), D(@"2", @"2 mg/kg")], @"routes": ev,
            @"responses": opi, @"default_dose": @"1", @"default_route": @"ev", @"default_response": @"standard", @"note": @"ipotensione e apnea brevi"},
          @{@"id": @"naloxone", @"name": @"Naloxone", @"group": @"Sedazione", @"kind": @"bolus", @"doses": @[D(@"0.04", @"0,04 mg"), D(@"0.1", @"0,1 mg"), D(@"0.4", @"0,4 mg")],
            @"routes": @[D(@"ev", @"EV"), D(@"im", @"IM")],
            @"responses": @[R(@"reale", @"Durata reale", @"30–90 min"), R(@"accelerata", @"Esaurimento accelerato", @"ri-sedazione dopo ~5 min")],
            @"default_dose": @"0.1", @"default_route": @"ev", @"default_response": @"reale", @"note": @"antagonizza morfina e fentanyl"},
        ];
    });
    return c;
}

+ (NSDictionary *)catalogEntry:(NSString *)drugId {
    for (NSDictionary *d in [self catalog]) if ([d[@"id"] isEqualToString:drugId]) return d;
    return nil;
}

@end

#pragma mark - Dose

@interface SFDose : NSObject
@property (nonatomic) NSInteger did;
@property (nonatomic, copy) NSString *drug, *dose, *route, *response, *doseLabel, *routeLabel, *name, *unit;
@property (nonatomic, copy) NSString *source, *also;   // chi l'ha data (monitor | regia) e chi l'ha segnata ANCHE (doppione)
@property (nonatomic) double amt, t0, stopAt;    // stopAt < 0 = non interrotta
@property (nonatomic) BOOL infusion;
@property (nonatomic, strong) NSMutableArray<NSArray<NSNumber *> *> *segs;   // infusione: [t, velocità]
@property (nonatomic, strong) NSMutableSet<NSString *> *fired;
@end
@implementation SFDose @end

// tempi dei boli (s): latenza, picco, fine plateau, fine
static void BolusT(SFDose *d, double T[4]) {
    NSString *g = d.drug; double a = d.amt;
    double t[4] = {30, 180, 900, 2700};
    if ([g isEqualToString:@"atropina"]) { double x[4] = {30, 180, 900, 2700}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"amiodarone"]) { double x[4] = {120, 1200, 3600, 10800}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"metoprololo"]) { double x[4] = {60, 900, 3600, 14400}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"magnesio"]) { double x[4] = {30, 120, 300, 900}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"liquidi"]) { double inf = a >= 500 ? 900 : 600; double x[4] = {60, inf, inf + 300, inf + 2700}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"nitroglicerina"]) { double x[4] = {60, 300, 900, 1800}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"adrenalina"]) { double x[4] = {15, 60, 120, 420}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"morfina"]) { double x[4] = {120, 900, 2700, 12600}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"fentanyl"]) { double x[4] = {45, 240, 900, 3000}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"midazolam"]) { double x[4] = {60, 240, 900, 2700}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"propofol"]) { double x[4] = {20, 90, 240, 720}; memcpy(t, x, sizeof t); }
    else if ([g isEqualToString:@"naloxone"]) {
        BOOL im = [d.route isEqualToString:@"im"], fast = [d.response isEqualToString:@"accelerata"];
        double x[4] = {im ? 150 : 30, im ? 600 : 120, fast ? (im ? 700 : 270) : (im ? 2400 : 1800), fast ? (im ? 1000 : 540) : (im ? 5400 : 3600)};
        memcpy(t, x, sizeof t);
    }
    memcpy(T, t, sizeof t);
}
// infusioni: latenza, tau di salita, tau di discesa (s)
static void InfT(SFDose *d, double *lat, double *tauOn, double *tauOff) {
    if ([d.drug isEqualToString:@"nitroglicerina_inf"]) { *lat = 30; *tauOn = 60; *tauOff = 120; }
    else { *lat = 45; *tauOn = 90; *tauOff = 150; }   // catecolamine: emivita ~2,5 min, regime ~5 min
}
static double InfLevel(SFDose *d, double now) {
    double lat, on, off; InfT(d, &lat, &on, &off);
    double x = 0;
    NSArray *s = d.segs;
    for (NSUInteger i = 0; i < s.count; i++) {
        double a = [s[i][0] doubleValue] + lat, tgt = [s[i][1] doubleValue];
        double b = i + 1 < s.count ? [s[i + 1][0] doubleValue] + lat : now;
        if (b > now) b = now;
        if (b <= a) continue;
        double tau = tgt >= x ? on : off;
        x = tgt + (x - tgt) * exp(-(b - a) / tau);
    }
    return x;
}
static double InfTarget(SFDose *d) { return [[d.segs.lastObject objectAtIndex:1] doubleValue]; }
static double InfMax(SFDose *d) { double m = 0; for (NSArray *s in d.segs) m = MAX(m, [s[1] doubleValue]); return m; }

// intensità della dose adesso (boli 0..1, infusioni nella loro unità)
static double Level(SFDose *d, double now) {
    if (d.infusion) return InfLevel(d, now);
    double T[4]; BolusT(d, T);
    double v = Bolus(now - d.t0, T);
    if (d.stopAt >= 0) v *= 1 - SS((now - d.stopAt) / 20.0);   // annullato dall'istruttore: sfuma in 20 s
    return v;
}
static BOOL Finished(SFDose *d, double now) {
    if (d.infusion) return d.stopAt >= 0 && now > d.stopAt + 60 && InfLevel(d, now) < 0.01 * MAX(1e-6, InfMax(d));
    double T[4]; BolusT(d, T);
    return now - d.t0 >= T[3] || (d.stopAt >= 0 && now - d.stopAt >= 20);
}

// oppioidi e sedativi: [rr, etco2, spo2, sys, dia, hr] per dose bassa / media / alta
static const double kOpi[4][3][6] = {
    {{-3, 3, -1, -4, -2, 0}, {-5, 5, -2, -7, -3, -2}, {-8, 9, -4, -10, -5, -3}},          // morfina 2/5/10 mg
    {{-4, 3, -1, -2, -1, -2}, {-6, 6, -3, -4, -2, -4}, {-9, 10, -5, -6, -3, -6}},         // fentanyl 50/100/200 µg
    {{-2, 2, -1, -4, -2, 0}, {-3, 3, -1, -6, -3, 0}, {-6, 6, -3, -12, -6, 2}},            // midazolam 1/2/5 mg
    {{-5, 3, -1, -12, -6, -3}, {-8, 6, -3, -20, -10, -5}, {-12, 10, -6, -32, -16, -8}},   // propofol 0,5/1/2 mg/kg
};
static int OpiIdx(NSString *g) { return [g isEqualToString:@"morfina"] ? 0 : [g isEqualToString:@"fentanyl"] ? 1 : [g isEqualToString:@"midazolam"] ? 2 : [g isEqualToString:@"propofol"] ? 3 : -1; }
static int DoseIdx(SFDose *d) {
    NSArray *ds = [SFDrugs catalogEntry:d.drug][@"doses"];
    for (NSUInteger i = 0; i < ds.count; i++) if ([ds[i][@"id"] isEqualToString:d.dose]) return (int)i;
    return 0;
}
static BOOL IsOpioid(NSString *g) { return [g isEqualToString:@"morfina"] || [g isEqualToString:@"fentanyl"]; }

// Effetto di UNA dose (senza le combinazioni). Gli effetti combinati (atropina satura, naloxone, tetto dei pressori)
// sono in -effectAt:. lvl = Level(d, now).
static SFDrugFx DoseFx(SFDose *d, double now, double lvl, SFDrugCtx c) {
    SFDrugFx f = {0, 0, 0, 0, 0, 0};
    SFRc rc = RClass(c);
    if (rc == RC_NONE || rc == RC_TDP) return f;          // senza polso nessun effetto emodinamico (la torsione è del modello d'arresto)
    NSString *g = d.drug; double x = now - d.t0, a = d.amt;
    // ipotensione (PAs < 90: ipovolemia, shock): vasodilatatori e inotropi negativi abbassano di più la PA (≈)
    double hypo = (c.sys > 0 && c.sys < 90) ? 1 + (90 - c.sys) / 30.0 : 1;
    if ([g isEqualToString:@"atropina"]) {
        // saturazione in -effectAt:; qui la stima della dose da sola
        double ctxF = [d.response isEqualToString:@"non_responder"] ? 0 : (rc == RC_SINUS ? (AvAdvanced(c) ? 0.05 : 1.0) : (rc == RC_AF || rc == RC_FLUTTER) ? 0.3 : rc == RC_OTHER ? 0.5 : 0);
        f.hr = 40 * (1 - exp(-lvl * a / 0.8)) * ctxF * Clamp((150 - c.hr) / 80.0, 0, 1);
    } else if ([g isEqualToString:@"amiodarone"]) {
        BOOL big = a >= 300;
        double frac = (rc == RC_AF || rc == RC_FLUTTER) ? (big ? 0.20 : 0.13) : rc == RC_VTP ? (big ? 0.10 : 0.07) : rc == RC_SVT ? 0.08 : 0;
        f.hr = rc == RC_SINUS ? -(big ? 8 : 5) * lvl : -frac * c.hr * lvl;
        double Th[4] = {60, 600, 900, 2400}, h = Bolus(x, Th) * (d.stopAt >= 0 ? 1 - SS((now - d.stopAt) / 20.0) : 1);
        f.sys = -(big ? 12 : 8) * h * hypo; f.dia = -(big ? 6 : 4) * h * hypo;
    } else if ([g isEqualToString:@"metoprololo"]) {
        double frac = a >= 5 ? 0.18 : 0.12;
        double k = (rc == RC_SINUS || rc == RC_AF || rc == RC_FLUTTER || rc == RC_SVT) ? 1.0 : rc == RC_VTP ? 0.0 : 0.5;
        f.hr = -frac * c.hr * k * lvl; f.sys = -(a >= 5 ? 10 : 6) * lvl * hypo; f.dia = -(a >= 5 ? 5 : 3) * lvl * hypo;   // shock cardiogeno / bradicardia: peggiora
    } else if ([g isEqualToString:@"magnesio"]) {
        f.sys = -5 * lvl; f.dia = -3 * lvl;
    } else if ([g isEqualToString:@"liquidi"]) {
        BOOL big = a >= 500;
        if ([d.response isEqualToString:@"non_responder"]) f.sys = (big ? 3 : 2) * lvl;
        else if ([d.response isEqualToString:@"sovraccarico"]) { f.spo2 = -(big ? 4 : 2) * lvl; f.rr = (big ? 5 : 3) * lvl; f.hr = (big ? 4 : 2) * lvl; }
        else {   // responder: pieno se ipoteso, poco se normoteso (≈: il normovolemico non aumenta la PA in modo rilevante)
            double k = Clamp((130 - c.sys) / 40.0, 0.25, 1);
            f.sys = (big ? 16 : 10) * lvl * k; f.dia = (big ? 8 : 5) * lvl * k; f.hr = -(c.hr > 90 ? (big ? 8 : 5) : 1) * lvl * k;
        }
    } else if ([g isEqualToString:@"noradrenalina"] || [g isEqualToString:@"adrenalina_inf"]) {
        BOOL nor = [g isEqualToString:@"noradrenalina"]; double k = [d.response isEqualToString:@"refrattario"] ? 0.35 : 1.0;
        double m = (nor ? 50 : 40) * (1 - exp(-lvl / 0.2)) * k;     // ΔPAM (mmHg)
        f.sys = 1.2 * m; f.dia = 0.9 * m;
        f.hr = nor ? (c.hr > 60 ? -0.1 * m : 0) : 35 * (1 - exp(-lvl / 0.12)) * (k < 1 ? 0.7 : 1);
    } else if ([g isEqualToString:@"nitroglicerina"] || [g isEqualToString:@"nitroglicerina_inf"]) {
        // calo maggiore se ipoteso (dipendenza dal precarico) e, in mmHg, se iperteso (≈)
        double kc = c.sys > 0 && c.sys < 100 ? 1 + (100 - c.sys) / 25.0 : MAX(1.0, c.sys / 120.0);
        double k = MIN(2.5, ([d.response isEqualToString:@"marcata"] ? 2.2 : 1.0) * kc);
        double s = d.infusion ? 35 * (1 - exp(-lvl / 60.0)) : 15 * lvl;
        f.sys = -s * k; f.dia = -0.5 * s * k; f.hr = 0.4 * s * MIN(k, 1.5);
    } else if ([g isEqualToString:@"adrenalina"]) {       // 1 mg con polso: dose da arresto, effetto violento e breve
        f.hr = 45 * lvl; f.sys = 70 * lvl; f.dia = 35 * lvl;   // crisi ipertensiva e tachicardia marcata (≈)
    } else if (OpiIdx(g) >= 0) {
        const double *e = kOpi[OpiIdx(g)][MIN(2, DoseIdx(d))];
        BOOL grave = [d.response isEqualToString:@"grave"];
        double rk = grave ? 1.8 : 1.0, sk = grave ? 2.5 : 1.0;
        double T[4]; BolusT(d, T);
        double ls = Bolus(x - 60, T) * (d.stopAt >= 0 ? 1 - SS((now - d.stopAt) / 20.0) : 1);   // la SpO2 segue con ~1 min di ritardo
        f.rr = e[0] * rk * lvl; f.etco2 = e[1] * rk * lvl; f.spo2 = e[2] * sk * ls; f.sys = e[3] * lvl * hypo; f.dia = e[4] * lvl * hypo; f.hr = e[5] * lvl;
    }
    return f;
}

static NSString *Cue(SFDose *d, SFDrugCtx c) {
    NSString *g = d.drug, *r = d.response; SFRc rc = RClass(c);
    if ([g isEqualToString:@"atropina"]) {
        if ([r isEqualToString:@"non_responder"] || (rc == RC_SINUS && AvAdvanced(c)) || rc == RC_VTP || rc == RC_SVT)
            return @"Risposta scarsa o assente (BAV avanzato, cuore denervato): considerare pacing o adrenalina/dopamina in infusione.";
        if (rc == RC_SINUS && c.hr >= 60) return @"Paziente senza bradicardia: tachicardia dopo ~1 min (massimo a 2–4 min), bocca secca, midriasi.";
        return @"FC in aumento dopo ~1 min, massimo a 2–4 min. Bocca secca, midriasi, cute calda e arrossata.";
    }
    if ([g isEqualToString:@"amiodarone"]) {
        if (rc == RC_NONE) return @"In arresto: registrato per i tempi critici, nessun effetto sui parametri.";
        NSString *s = rc == RC_SINUS ? @"Ritmo sinusale: lieve bradicardia e lieve calo della PA durante l'infusione."
                                     : @"Rallentamento graduale della risposta ventricolare in 10–20 min; lieve calo della PA durante l'infusione.";
        if (c.sys > 0 && c.sys < 90) s = [s stringByAppendingString:@" Paziente ipoteso: il calo della PA è maggiore."];
        return [r isEqualToString:@"converte"] ? [s stringByAppendingString:@" Conversione a ritmo sinusale a ~10–15 min (accelerata per la simulazione: nella realtà spesso ore)."] : s;
    }
    if ([g isEqualToString:@"metoprololo"]) {
        if (rc == RC_VTP) return @"TV: il betabloccante non la interrompe; nessun effetto sulla frequenza.";
        if ((c.sys > 0 && c.sys < 90) || c.hr < 60) return @"Controindicato qui: in ipotensione / shock cardiogeno o bradicardia il paziente PEGGIORA (FC e PA in calo).";
        return @"FC in calo in 5–15 min, lieve calo della PA. Attenzione a bradicardia, ipotensione, broncospasmo.";
    }
    if ([g isEqualToString:@"magnesio"]) return [r isEqualToString:@"non_termina"] ? @"Torsione non soppressa: 2° bolo dopo 5–15 min; se senza polso defibrillare."
                                                                                  : @"Torsione di punta soppressa in 1–5 min (Tzivoni 1988); vampate, lieve calo della PA.";
    if ([g isEqualToString:@"liquidi"]) {
        if ([r isEqualToString:@"non_responder"]) return @"Nessuna risposta emodinamica (non responder).";
        if ([r isEqualToString:@"sovraccarico"]) return @"Nessun beneficio: SpO₂ in calo, FR in aumento (congestione), crepitii alle basi.";
        if (c.sys >= 110) return @"Paziente non ipoteso: effetto minimo sulla PA (normovolemico).";
        return @"PA in aumento e FC in lieve calo verso la fine del bolo; l'effetto si riduce in 30–60 min.";
    }
    if ([g isEqualToString:@"noradrenalina"]) return @"PAM in aumento in 1–2 min, a regime in ~5 min; FC stabile o in lieve calo. Allo stop la PA scende in 5–10 min.";
    if ([g isEqualToString:@"adrenalina_inf"]) return @"PAM e FC in aumento in 1–2 min, a regime in ~5 min; possibili extrasistoli. Allo stop calo in 5–10 min.";
    if (([g isEqualToString:@"nitroglicerina"] || [g isEqualToString:@"nitroglicerina_inf"]) && c.sys > 0 && c.sys < 100)
        return @"Controindicata in ipotensione: calo della PA GRAVE, tachicardia riflessa, possibile sincope.";
    if ([g isEqualToString:@"nitroglicerina"]) return [r isEqualToString:@"marcata"] ? @"Ipotensione marcata (dipendenza dal precarico: infarto del VD, ipovolemia), tachicardia riflessa."
                                                                                     : @"PA in calo in 1–3 min, massimo a ~5 min, tachicardia riflessa; cefalea. Durata 30–60 min.";
    if ([g isEqualToString:@"nitroglicerina_inf"]) return @"PA in calo in 1–2 min, titolabile; allo stop risale in pochi minuti.";
    if ([g isEqualToString:@"adrenalina"]) return rc == RC_NONE ? @"In arresto: registrata per i tempi critici; EtCO₂ e diastolica ART del modello d'arresto per pochi minuti."
                                                                : @"Dose da arresto in paziente con polso: crisi ipertensiva e tachicardia marcata per alcuni minuti; possibili extrasistoli o TV (se vuoi, cambiale tu dal ritmo).";
    if ([g isEqualToString:@"naloxone"]) return [r isEqualToString:@"accelerata"] ? @"Ripresa del respiro in 1–2 min; esaurimento accelerato: ri-sedazione dopo ~5 min se l'oppioide è ancora attivo. Senza oppioidi (o con solo midazolam/propofol): nessun effetto."
                                                                                  : @"Ripresa del respiro e della coscienza in 1–2 min; agitazione, tachicardia. Dura 30–90 min: ri-sedazione possibile. Senza oppioidi (o con solo midazolam/propofol): nessun effetto.";
    NSString *grave = [r isEqualToString:@"grave"] ? @" Depressione marcata: apnea possibile (se la vuoi, FR 0 dal pannello Respiro)." : @"";
    if ([g isEqualToString:@"morfina"]) return [@"FR in calo ed EtCO₂ in aumento in 5–20 min, SpO₂ in lento calo; miosi, sedazione, lieve ipotensione. Dura 3–4 h." stringByAppendingString:grave];
    if ([g isEqualToString:@"fentanyl"]) return [@"Effetto in 1–3 min, picco a 3–5 min, dura 30–60 min: FR in calo, EtCO₂ in aumento, miosi." stringByAppendingString:grave];
    if ([g isEqualToString:@"midazolam"]) return [@"Sedazione in 1–3 min, picco a 3–5 min: FR in lieve calo, lieve calo della PA." stringByAppendingString:grave];
    if ([g isEqualToString:@"propofol"]) return [@"Perdita di coscienza in ~30 s; ipotensione e ipoventilazione per 5–10 min." stringByAppendingString:grave];
    return @"";
}


#pragma mark - Valori effettivi

SFDrugFx SFDrugEffective(SFDrugCtx c, SFDrugFx d) {
    SFDrugFx v = {c.hr, c.sys, c.dia, c.rr, c.etco2, c.spo2};
    if (!c.pulse) return v;
    if (c.hr > 0) v.hr = Clamp(c.hr + d.hr, MIN(c.hr, 30), MAX(c.hr, 190));
    if (c.sys > 0) v.sys = Clamp(c.sys + d.sys, MIN(c.sys, 45), MAX(c.sys, 230));
    if (c.dia > 0) v.dia = Clamp(c.dia + d.dia, MIN(c.dia, 20), MAX(c.dia, 140));
    if (c.sys > c.dia && v.dia > v.sys - 8) v.dia = MAX(MIN(c.dia, 20), v.sys - 8);
    if (c.rr >= 1) v.rr = Clamp(c.rr + d.rr, MIN(c.rr, 4), MAX(c.rr, 45));
    if (c.etco2 >= 1) v.etco2 = Clamp(c.etco2 + d.etco2, MIN(c.etco2, 10), MAX(c.etco2, 90));
    v.spo2 = Clamp(c.spo2 + d.spo2, MIN(c.spo2, 50), MAX(c.spo2, 100));
    return v;
}

#pragma mark - Modello

static NSString *BaseName(NSString *g) {
    static NSDictionary *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = @{@"adrenalina": @"Adrenalina", @"adrenalina_inf": @"adrenalina", @"noradrenalina": @"noradrenalina",
                                  @"nitroglicerina_inf": @"nitroglicerina", @"magnesio": @"Magnesio solfato", @"liquidi": @"Bolo di liquidi"}; });
    return m[g] ?: [SFDrugs catalogEntry:g][@"name"];
}
static NSDictionary *Pick(NSArray *opts, id want, NSString *def, BOOL numeric) {
    if (!want || want == [NSNull null]) want = def;
    if ([want isKindOfClass:[NSNumber class]] && !numeric) want = [want stringValue];
    for (NSDictionary *o in opts) {
        if (numeric) {
            double w = [want isKindOfClass:[NSString class]] ? [[want stringByReplacingOccurrencesOfString:@"," withString:@"."] doubleValue] : [want isKindOfClass:[NSNumber class]] ? [want doubleValue] : NAN;
            if (fabs([o[@"id"] doubleValue] - w) < 1e-9) return o;
        } else if ([want isKindOfClass:[NSString class]] && [o[@"id"] isEqualToString:want]) return o;
    }
    return nil;
}
const double kSFDrugDupWindow = 60.0;
static NSString *Ids(NSArray *opts) { NSMutableArray *a = [NSMutableArray array]; for (NSDictionary *o in opts) [a addObject:o[@"id"]]; return [a componentsJoinedByString:@", "]; }

@implementation SFDrugs {
    NSMutableArray<SFDose *> *_doses;
    NSInteger _nextId;
    NSMutableDictionary<NSString *, NSNumber *> *_given;   // somministrazioni vere per farmaco (amiodarone dal monitor: 300 poi 150)
    NSUInteger _mut;
}

- (instancetype)init { if ((self = [super init])) { _doses = [NSMutableArray array]; _nextId = 1; _given = [NSMutableDictionary dictionary]; } return self; }
- (BOOL)isEmpty { return _doses.count == 0; }
- (NSUInteger)mutation { return _mut; }
- (void)clear { if (_doses.count) _mut++; [_doses removeAllObjects]; [_given removeAllObjects]; }
- (NSInteger)givenCount:(NSString *)drug { return _given[drug].integerValue; }
- (void)shift:(double)d {
    if (d <= 0) return;
    for (SFDose *x in _doses) {
        x.t0 += d; if (x.stopAt >= 0) x.stopAt += d;
        for (NSUInteger i = 0; i < x.segs.count; i++) x.segs[i] = @[@([x.segs[i][0] doubleValue] + d), x.segs[i][1]];
    }
    _mut++;
}

- (NSDictionary *)give:(NSDictionary *)req at:(double)now ctx:(SFDrugCtx)ctx error:(NSString **)error {
    NSString *g = [req[@"drug"] isKindOfClass:[NSString class]] ? req[@"drug"] : nil;
    NSDictionary *e = g ? [SFDrugs catalogEntry:g] : nil;
    if (!e) { if (error) *error = [@"drug: unknown; allowed: " stringByAppendingString:Ids([SFDrugs catalog])]; return nil; }
    NSDictionary *dose = Pick(e[@"doses"], req[@"dose"], e[@"default_dose"], YES);
    if (!dose) { if (error) *error = [NSString stringWithFormat:@"dose: allowed for %@: %@", g, Ids(e[@"doses"])]; return nil; }
    NSDictionary *route = Pick(e[@"routes"], req[@"route"], e[@"default_route"], NO);
    if (!route) { if (error) *error = [NSString stringWithFormat:@"route: allowed for %@: %@", g, Ids(e[@"routes"])]; return nil; }
    BOOL hasResp = req[@"response"] && req[@"response"] != [NSNull null];
    NSDictionary *resp = Pick(e[@"responses"], req[@"response"], e[@"default_response"], NO);
    if (!resp) { if (error) *error = [NSString stringWithFormat:@"response: allowed for %@: %@", g, Ids(e[@"responses"])]; return nil; }
    BOOL inf = [e[@"kind"] isEqualToString:@"infusion"];
    NSString *unit = e[@"unit"] ?: @"";
    double amt = [dose[@"id"] doubleValue];
    // DOPPIONE: lo stesso bolo segnato dal monitor (tasto evento del dispositivo) e dato dal controller/regia entro
    // kSFDrugDupWindow s (in qualsiasi ordine) è UNA somministrazione: la seconda non aggiunge effetto né dose, solo la fonte.
    NSString *src = [req[@"source"] isEqual:@"monitor"] ? @"monitor" : [req[@"source"] isEqual:@"registro"] ? @"registro" : @"regia";
    if (!inf) for (SFDose *x in [_doses reverseObjectEnumerator]) {
        if (![x.drug isEqualToString:g] || x.stopAt >= 0 || [x.source isEqualToString:src] || [[x.also componentsSeparatedByString:@","] containsObject:src] || now - x.t0 > kSFDrugDupWindow || now < x.t0) continue;
        x.also = x.also ? [x.also stringByAppendingFormat:@",%@", src] : src;
        if (![src isEqualToString:@"monitor"] && hasResp) x.response = resp[@"id"];   // la risposta scelta dall'istruttore vale
        _mut++;
        return @{@"id": @(x.did), @"titrated": @NO, @"duplicate": @YES,
                 @"text": [NSString stringWithFormat:@"%@: %@ %@ (già registrata %@)", [src isEqualToString:@"monitor"] ? @"Segnato anche a monitor" : [src isEqualToString:@"registro"] ? @"Segnato anche nel registro" : @"Dato anche dal controller",
                           [BaseName(g) lowercaseString], x.doseLabel, [x.source isEqualToString:@"monitor"] ? @"dal monitor" : [x.source isEqualToString:@"registro"] ? @"dal registro" : @"dalla regia"]};
    }
    if (inf) {   // infusione già in corso: titolazione
        for (SFDose *x in _doses) if ([x.drug isEqualToString:g] && x.stopAt < 0) {
            NSString *from = x.doseLabel;
            [x.segs addObject:@[@(now), @(amt)]];
            x.amt = amt; x.dose = dose[@"id"]; x.doseLabel = dose[@"label"];
            if (hasResp) x.response = resp[@"id"];
            _mut++;
            return @{@"id": @(x.did), @"titrated": @YES,
                     @"text": [NSString stringWithFormat:@"Infusione di %@: %@ → %@ %@", BaseName(g), from, dose[@"label"], unit]};
        }
    }
    SFDose *x = [SFDose new];
    x.did = _nextId++; x.drug = g; x.name = e[@"name"]; x.unit = unit; x.dose = dose[@"id"]; x.doseLabel = dose[@"label"]; x.amt = amt;
    x.route = route[@"id"]; x.routeLabel = route[@"label"]; x.response = resp[@"id"]; x.t0 = now; x.stopAt = -1; x.infusion = inf;
    x.segs = [NSMutableArray arrayWithObject:@[@(now), @(amt)]]; x.fired = [NSMutableSet set]; x.source = src;
    _given[g] = @(_given[g].integerValue + 1);
    [_doses addObject:x]; _mut++;
    NSString *text = inf ? [NSString stringWithFormat:@"Infusione di %@ %@ %@", BaseName(g), dose[@"label"], unit]
                         : [NSString stringWithFormat:@"%@ %@ %@", BaseName(g), dose[@"label"], route[@"label"]];
    if (![resp[@"id"] isEqualToString:e[@"default_response"]]) text = [text stringByAppendingFormat:@" (%@)", [resp[@"label"] lowercaseString]];
    return @{@"id": @(x.did), @"titrated": @NO, @"text": text};
}

- (NSArray<NSString *> *)stop:(NSInteger)doseId at:(double)now {
    NSMutableArray *out = [NSMutableArray array];
    for (SFDose *x in _doses) {
        if ((doseId >= 0 && x.did != doseId) || x.stopAt >= 0 || Finished(x, now)) continue;
        x.stopAt = now;
        if (x.infusion) { [x.segs addObject:@[@(now), @0]]; [out addObject:[NSString stringWithFormat:@"Infusione di %@ interrotta", BaseName(x.drug)]]; }
        else [out addObject:[NSString stringWithFormat:@"Effetto annullato dall'istruttore: %@ %@", [BaseName(x.drug) lowercaseString], x.doseLabel]];
        _mut++;
    }
    return out;
}

static double NaloxBlock(double amt) { return amt >= 0.4 ? 1.0 : amt >= 0.1 ? 0.8 : 0.5; }

- (SFDrugFx)effectAt:(double)now ctx:(SFDrugCtx)c {
    SFDrugFx t = {0, 0, 0, 0, 0, 0}, opi = {0, 0, 0, 0, 0, 0}, pr = {0, 0, 0, 0, 0, 0};
    SFRc rc = RClass(c);
    if (rc == RC_NONE || rc == RC_TDP || !_doses.count) return t;
    double atr = 0, free = 1, opiPres = 0, met = 0;
    for (SFDose *x in _doses) {
        double l = Level(x, now);
        if (l <= 0) continue;
        if ([x.drug isEqualToString:@"atropina"]) { if (![x.response isEqualToString:@"non_responder"]) atr += l * x.amt; continue; }
        if ([x.drug isEqualToString:@"naloxone"]) { free *= 1 - l * NaloxBlock(x.amt); continue; }
        SFDrugFx f = DoseFx(x, now, l, c);
        if ([x.drug isEqualToString:@"metoprololo"]) { met += f.hr; f.hr = 0; }
        SFDrugFx *dst = IsOpioid(x.drug) ? &opi : ([x.drug isEqualToString:@"noradrenalina"] || [x.drug isEqualToString:@"adrenalina_inf"]) ? &pr : &t;
        if (IsOpioid(x.drug)) opiPres += l;
        dst->hr += f.hr; dst->sys += f.sys; dst->dia += f.dia; dst->rr += f.rr; dst->etco2 += f.etco2; dst->spo2 += f.spo2;
    }
    // atropina: dosi cumulative con saturazione (vagolisi completa ~3 mg)
    if (atr > 0) {
        double ctxF = rc == RC_SINUS ? (AvAdvanced(c) ? 0.05 : 1.0) : (rc == RC_AF || rc == RC_FLUTTER) ? 0.3 : rc == RC_OTHER ? 0.5 : 0;
        t.hr += 40 * (1 - exp(-atr / 0.8)) * ctxF * Clamp((150 - c.hr) / 80.0, 0, 1);
    }
    t.hr += MAX(met, -0.35 * c.hr);                       // metoprololo: al massimo -35 %
    // naloxone: antagonismo degli oppioidi (morfina, fentanyl) + breve risveglio simpatico
    double A = 1 - free, k = 1 - A;
    t.hr += opi.hr * k + 8 * A * MIN(1.0, opiPres); t.sys += opi.sys * k + 10 * A * MIN(1.0, opiPres); t.dia += opi.dia * k;
    t.rr += opi.rr * k; t.etco2 += opi.etco2 * k; t.spo2 += opi.spo2 * k;
    // pressori insieme: aumento della PAM con tetto morbido (~55 mmHg)
    double m = (pr.sys + 2 * pr.dia) / 3.0;
    double sc = m > 1e-6 ? 55 * tanh(m / 55) / m : 1;
    t.sys += pr.sys * sc; t.dia += pr.dia * sc; t.hr += pr.hr;
    return t;
}

- (NSArray<NSDictionary *> *)dueEventsAt:(double)now ctx:(SFDrugCtx)c {
    NSMutableArray *out = nil;
    SFRc rc = RClass(c);
    for (SFDose *x in _doses) {
        if (x.stopAt >= 0) continue;
        double t = now - x.t0;
        NSDictionary *ev = nil;
        if ([x.drug isEqualToString:@"amiodarone"] && [x.response isEqualToString:@"converte"] && ![x.fired containsObject:@"convert"]) {
            BOOL fast = rc == RC_VTP || rc == RC_SVT;
            if (t >= (fast ? 600 : 900)) {
                [x.fired addObject:@"convert"];
                if (rc == RC_AF || rc == RC_FLUTTER || fast) ev = @{@"kind": @"convert", @"to": @"sinus", @"drug": x.drug, @"text": @"Amiodarone: conversione a ritmo sinusale"};
            }
        } else if ([x.drug isEqualToString:@"magnesio"] && [x.response isEqualToString:@"termina"] && ![x.fired containsObject:@"convert"] && t >= 90) {
            [x.fired addObject:@"convert"];
            if (rc == RC_TDP) ev = @{@"kind": @"convert", @"to": @"torsades_end", @"drug": x.drug, @"text": @"Magnesio: torsione di punta soppressa"};
        } else if ([x.drug isEqualToString:@"naloxone"] && ![x.fired containsObject:@"wear"]) {
            double T[4]; BolusT(x, T);
            if (t >= T[2]) {
                [x.fired addObject:@"wear"];
                BOOL opioid = NO; for (SFDose *y in _doses) if (IsOpioid(y.drug) && Level(y, now) > 0.3) opioid = YES;
                if (opioid) ev = @{@"kind": @"note", @"drug": x.drug, @"text": @"Naloxone in esaurimento: possibile ri-sedazione (oppioide ancora attivo)"};
            }
        }
        if (ev) { if (!out) out = [NSMutableArray array]; [out addObject:ev]; _mut++; }
    }
    return out ?: @[];
}

static NSDictionary *FxDict(SFDrugFx f) {
    return @{@"hr": @(lround(f.hr)), @"sys": @(lround(f.sys)), @"dia": @(lround(f.dia)), @"rr": @(lround(f.rr)), @"etco2": @(lround(f.etco2)), @"spo2": @(lround(f.spo2))};
}

- (NSDictionary *)stateAt:(double)now ctx:(SFDrugCtx)c {
    NSMutableArray *gone = [NSMutableArray array];
    for (SFDose *x in _doses) if (Finished(x, now)) [gone addObject:x];
    if (gone.count) { [_doses removeObjectsInArray:gone]; _mut++; }
    NSMutableArray *act = [NSMutableArray array];
    for (SFDose *x in _doses) {
        double t = MAX(0.0, now - x.t0), l = Level(x, now);
        NSString *ph, *pl; id progress = [NSNull null], next = [NSNull null]; double level;
        if (x.infusion) {
            double lat, on, off, tgt = InfTarget(x), mx = MAX(1e-6, InfMax(x)); InfT(x, &lat, &on, &off);
            level = Clamp(l / mx, 0, 1);
            if (x.stopAt >= 0) { ph = @"offset"; pl = @"Interrotta: effetto in calo"; }
            else if (t < lat) { ph = @"latency"; pl = @"Latenza"; next = @(lround(lat - t)); }
            else if (l < 0.9 * tgt) { ph = @"rising"; pl = @"In aumento"; }
            else if (l > 1.1 * tgt) { ph = @"falling"; pl = @"In calo verso la nuova velocità"; }
            else { ph = @"steady"; pl = @"A regime"; }
        } else {
            double T[4]; BolusT(x, T);
            level = l; progress = @(round(Clamp(t / T[3], 0, 1) * 1000) / 1000.0);
            if (x.stopAt >= 0) { ph = @"cancelled"; pl = @"Annullato: effetto in dissolvenza"; }
            else if (t < T[0]) { ph = @"latency"; pl = @"Latenza"; next = @(lround(T[0] - t)); }
            else if (t < T[1]) { ph = @"rising"; pl = @"Effetto in aumento"; next = @(lround(T[1] - t)); }
            else if (t < T[2]) { ph = @"peak"; pl = @"Effetto massimo"; next = @(lround(T[2] - t)); }
            else { ph = @"falling"; pl = @"Effetto in calo"; next = @(lround(T[3] - t)); }
        }
        SFDrugFx f = DoseFx(x, now, l, c);
        if ([x.drug isEqualToString:@"atropina"]) {   // da sola (senza le altre dosi)
            SFRc rc = RClass(c);
            double ctxF = [x.response isEqualToString:@"non_responder"] ? 0 : rc == RC_SINUS ? (AvAdvanced(c) ? 0.05 : 1.0) : (rc == RC_AF || rc == RC_FLUTTER) ? 0.3 : rc == RC_OTHER ? 0.5 : 0;
            f.hr = 40 * (1 - exp(-l * x.amt / 0.8)) * ctxF * Clamp((150 - c.hr) / 80.0, 0, 1);
        }
        NSDictionary *e = [SFDrugs catalogEntry:x.drug];
        NSString *respLabel = x.response; for (NSDictionary *r in e[@"responses"]) if ([r[@"id"] isEqualToString:x.response]) respLabel = r[@"label"];
        [act addObject:@{@"id": @(x.did), @"drug": x.drug, @"name": x.name, @"kind": x.infusion ? @"infusion" : @"bolus",
                         @"dose": x.dose, @"dose_label": x.infusion ? [NSString stringWithFormat:@"%@ %@", x.doseLabel, x.unit] : x.doseLabel,
                         @"route": x.route, @"route_label": x.routeLabel, @"response": x.response, @"response_label": respLabel,
                         @"elapsed_s": @(lround(t)), @"phase": ph, @"phase_label": pl, @"progress": progress, @"next_s": next,
                         @"level": @(round(level * 1000) / 1000.0), @"stopped": @((BOOL)(x.stopAt >= 0)), @"source": x.source ?: @"regia", @"also": x.also ?: [NSNull null], @"cue": Cue(x, c), @"effect": FxDict(f)}];
    }
    return @{@"active": act, @"effect": FxDict([self effectAt:now ctx:c])};
}

@end
