#import "CtlTx12.h"
#import "CtlUI.h"
#import "CtlEcgMorph.h"
#import "CtlEcgThumb.h"

BOOL CtlTypeOld = NO;
NSString *const CtlTx12Yes = @"Centralizzare il paziente";
NSString *const CtlTx12No = @"Non centralizzare il paziente";

static NSString *Str(id v) { return [v isKindOfClass:[NSString class]] && [v length] ? v : nil; }
static NSNumber *Num(id v) { return [v isKindOfClass:[NSNumber class]] ? v : nil; }
static NSDictionary *Dict(id v) { return [v isKindOfClass:[NSDictionary class]] ? v : nil; }
#define F(...) [NSString stringWithFormat:__VA_ARGS__]

#pragma mark - Analisi

static NSString *MmText(double mm) { return mm > 0 ? F(@"%@ mm", [F(@"%.1f", mm) stringByReplacingOccurrencesOfString:@".0" withString:@""]) : @"≥ 2 mm"; }
static NSString *AxisText(NSInteger a) {
    NSString *s = F(@"%@%ld°", a > 0 ? @"+" : (a < 0 ? @"−" : @""), (long)labs(a));
    if (a < -30 && a >= -90) return [s stringByAppendingString:@" (deviazione assiale sinistra)"];
    if (a > 90 && a <= 180) return [s stringByAppendingString:@" (deviazione assiale destra)"];
    if (a < -90) return [s stringByAppendingString:@" (asse estremo)"];
    return [s stringByAppendingString:@" (normale)"];
}

NSDictionary *CtlTx12Analyze(NSDictionary *snap, NSDictionary *fb) {
    snap = snap ?: @{}; fb = fb ?: @{};
    NSString *rh = Str(snap[@"rhythm"]) ?: @"sinus";
    CtlMorph *m = CtlEcgParse(snap[@"ecg_morphology"]);
    NSDictionary *md = Dict(snap[@"ecg_morphology"]);
    NSNumber *hrN = Num(snap[@"heart_rate_bpm"]) ?: Num(fb[@"hr"]);
    if ([snap[@"_frozen"] boolValue] && Num(fb[@"hr"])) hrN = fb[@"hr"];     // stato congelato in regia: la FC giusta è quella della voce
    NSInteger hr = hrN ? hrN.integerValue : -1;
    NSInteger atr = Num(snap[@"atrial_rate_bpm"]).integerValue;
    BOOL elec = !([snap[@"electrodes"] isEqual:@NO] || [fb[@"electrodes"] isEqual:@NO]);
    NSString *fl = Str(snap[@"flutter_conduction"]) ?: @"2:1";
    NSArray *ex = m.extra ?: @[];
    BOOL has = NO;
#define HAS(x) (has = [ex containsObject:x])
    NSMutableArray *rows = [NSMutableArray array], *find = [NSMutableArray array], *thumbs = [NSMutableArray array];
    BOOL arrest = [@[@"vf", @"vt", @"asystole", @"pea"] containsObject:rh];
    NSString *av = m.av;

    // ---- ritmo
    NSString *rName;
    if ([rh isEqualToString:@"afib"]) rName = hr > 110 ? @"Fibrillazione atriale ad alta risposta ventricolare" : (hr >= 0 && hr < 60 ? @"Fibrillazione atriale a bassa risposta ventricolare" : @"Fibrillazione atriale");
    else if ([rh isEqualToString:@"atrial_flutter"]) rName = [fl isEqualToString:@"variable"] ? @"Flutter atriale a conduzione variabile" : F(@"Flutter atriale con conduzione %@", fl);
    else if ([rh isEqualToString:@"svt"]) rName = @"Tachicardia parossistica sopraventricolare (TPSV)";
    else if ([rh isEqualToString:@"vt_pulse"]) rName = @"Tachicardia ventricolare monomorfa";
    else if ([rh isEqualToString:@"torsades"]) rName = @"Torsione di punta (TV polimorfa)";
    else if ([rh isEqualToString:@"vf"]) rName = @"Fibrillazione ventricolare";
    else if ([rh isEqualToString:@"vt"]) rName = @"Tachicardia ventricolare senza polso";
    else if ([rh isEqualToString:@"asystole"]) rName = @"Asistolia";
    else if ([rh isEqualToString:@"pea"]) rName = @"Attività elettrica senza polso (PEA)";
    else {
        NSString *base = hr >= 0 ? (hr > 100 ? @"Tachicardia sinusale" : (hr < 60 ? @"Bradicardia sinusale" : @"Ritmo sinusale"))
                                 : ([rh isEqualToString:@"sinus_tachycardia"] ? @"Tachicardia sinusale" : ([rh isEqualToString:@"sinus_bradycardia"] ? @"Bradicardia sinusale" : @"Ritmo sinusale"));
        NSDictionary *avn = @{@"first": @"con BAV di 1° grado", @"mobitz1": @"con BAV di 2° grado tipo Mobitz I (Wenckebach)", @"mobitz2": @"con BAV di 2° grado tipo Mobitz II",
                              @"2to1": @"con BAV di 2° grado 2:1", @"high_grade": @"con BAV avanzato (3:1)"};
        if ([av isEqualToString:@"third"]) rName = F(@"BAV di 3° grado (completo) con ritmo di scappamento %@", [m.esc isEqualToString:@"junctional"] ? @"giunzionale (QRS stretto)" : @"ventricolare (QRS largo)");
        else rName = avn[av] ? F(@"%@ %@", [av isEqualToString:@"first"] ? base : @"Ritmo sinusale", avn[av]) : base;
    }
    [rows addObject:@[@"Ritmo", elec ? rName : @"non valutabile (elettrodi non collegati)"]];
    NSString *fc = hr < 0 ? @"non misurabile" : F(@"%ld/min", (long)hr);
    if (atr > 0 && ![av isEqualToString:@"none"] && ![av isEqualToString:@"first"]) fc = F(@"%@ ventricolare · atri %ld/min", fc, (long)atr);
    if ([rh isEqualToString:@"atrial_flutter"]) fc = F(@"%@ ventricolare · onde F circa 300/min", fc);
    [rows addObject:@[@"Frequenza", fc]];
    NSString *reg = @"regolare";
    if ([rh isEqualToString:@"afib"]) reg = @"irregolarmente irregolare";
    else if ([rh isEqualToString:@"torsades"] || arrest) reg = arrest && ![rh isEqualToString:@"vt"] ? @"—" : @"irregolare";
    else if ([rh isEqualToString:@"atrial_flutter"] && [fl isEqualToString:@"variable"]) reg = @"irregolare (conduzione variabile)";
    else if ([av isEqualToString:@"mobitz1"]) reg = @"irregolare: battiti raggruppati, pausa dopo la P bloccata";
    else if ([av isEqualToString:@"mobitz2"]) reg = @"irregolare: pause improvvise da P bloccate";
    [rows addObject:@[@"Regolarità", reg]];
    NSString *pw = @"presenti, una per ogni QRS";
    if ([rh isEqualToString:@"afib"]) pw = @"assenti: onde f di fibrillazione";
    else if ([rh isEqualToString:@"atrial_flutter"]) pw = @"onde F a dente di sega in II, III, aVF e V1";
    else if ([rh isEqualToString:@"svt"]) pw = @"non visibili (nascoste nel QRS)";
    else if ([@[@"vt_pulse", @"torsades", @"vf", @"vt"] containsObject:rh]) pw = @"non riconoscibili";
    else if ([rh isEqualToString:@"asystole"]) pw = @"assenti";
    else if ([av isEqualToString:@"third"]) pw = @"regolari ma dissociate dai QRS";
    else if ([av isEqualToString:@"2to1"]) pw = @"due P per ogni QRS";
    else if ([av isEqualToString:@"high_grade"]) pw = @"tre P per ogni QRS";
    else if ([av isEqualToString:@"mobitz1"] || [av isEqualToString:@"mobitz2"]) pw = @"presenti, alcune non condotte";
    if (HAS(@"hyperkalemia_severe")) pw = @"appiattite o assenti";
    [rows addObject:@[@"Onde P", pw]];

    // ---- misure: quelle della carta (monitor) se ci sono, altrimenti stimate dalla morfologia
    NSDictionary *ms = Dict(snap[@"measures"]);
    BOOL measured = ms.count > 0;
    NSNumber *pr = measured ? Num(ms[@"prMs"]) : nil, *qrs = Num(ms[@"qrsMs"]), *qt = Num(ms[@"qtMs"]), *qtc = Num(ms[@"qtcMs"]), *ax = Num(ms[@"axisQrs"]);
    if (!measured) {
        BOOL noP = [@[@"afib", @"atrial_flutter", @"svt", @"vt_pulse", @"torsades", @"vf", @"vt", @"asystole", @"pea"] containsObject:rh] || [av isEqualToString:@"third"] || [ex containsObject:@"hyperkalemia_severe"];
        pr = noP ? nil : @([av isEqualToString:@"first"] ? (m.pr > 0 ? m.pr : 280) : ([ex containsObject:@"wpw"] ? 100 : 160));
        NSInteger q = 90;
        if ([m.bbb isEqualToString:@"lbbb"]) q = 150; else if (![m.bbb isEqualToString:@"none"] && ![m.bbb isEqualToString:@"lafb"]) q = 140;
        if ([ex containsObject:@"wpw"]) q = MAX(q, 120);
        if ([ex containsObject:@"hyperkalemia_severe"]) q = 170;
        if ([@[@"vt_pulse", @"torsades", @"vt"] containsObject:rh] || ([av isEqualToString:@"third"] && ![m.esc isEqualToString:@"junctional"])) q = 160;
        qrs = @(q);
        NSInteger c = 420;
        if ([ex containsObject:@"long_qt"]) c = 530; else if ([ex containsObject:@"hypothermia"]) c = 500; else if ([ex containsObject:@"hypokalemia"]) c = 480;
        double rr = hr > 0 ? 60.0 / hr : 1.0;
        qtc = @(c); qt = @((NSInteger)lround(c * sqrt(rr)));
        NSInteger a = 60;
        if ([m.bbb isEqualToString:@"lafb"] || [m.bbb isEqualToString:@"rbbb_lafb"]) a = -60; else if ([m.bbb isEqualToString:@"lbbb"]) a = -30;
        else if ([ex containsObject:@"pe"]) a = 100; else if ([ex containsObject:@"lvh"]) a = -15;
        ax = @(a);
    }
    if (elec && !arrest) {
        [rows addObject:@[@"PR", pr ? F(@"%@ ms%@", pr, pr.integerValue > 200 ? @" (lungo)" : (pr.integerValue < 120 ? @" (corto)" : @"")) : @"non misurabile"]];
        if (qrs) [rows addObject:@[@"QRS", F(@"%@ ms%@", qrs, qrs.integerValue >= 120 ? @" (largo)" : @"")]];
        if (qt && qtc) [rows addObject:@[@"QT / QTc", F(@"%@ / %@ ms%@", qt, qtc, qtc.integerValue > 470 ? @" (QTc lungo)" : @"")]];
        if (ax) [rows addObject:@[@"Asse del QRS", AxisText(ax.integerValue)]];
    }
    NSString *measNote = !elec || arrest ? @"" : (measured ? @"Misure dalla carta trasmessa (calcolo del monitor)." : @"Misure stimate dalla morfologia (la trasmissione non porta le misure della carta).");

    // ---- reperti
    double mm = m.stMm; NSString *st = m.st;
    NSDictionary *stF = @{
        @"stemi_inferior": F(@"Sopraslivellamento del tratto ST in II, III e aVF (%@), sottoslivellamento speculare in I e aVL", MmText(mm)),
        @"stemi_inferoposterior": F(@"Sopraslivellamento ST in II, III e aVF (%@) con sottoslivellamento in V1–V3 e R alta in V2: estensione posteriore", MmText(mm)),
        @"stemi_anterior": F(@"Sopraslivellamento ST da V1 a V4 (%@), speculare in III e aVF", MmText(mm)),
        @"stemi_lateral": F(@"Sopraslivellamento ST in I, aVL, V5 e V6 (%@), speculare in III e aVF", MmText(mm)),
        @"stemi_posterior": @"Sottoslivellamento ST orizzontale in V1–V3 con R alta e T positive: equivalente di STEMI posteriore (confermare in V7–V9)",
        @"nstemi_depression": F(@"Sottoslivellamento ST orizzontale o discendente (%@) in più derivazioni, senza sopraslivellamento", MmText(mm)),
        @"left_main": @"Sottoslivellamento ST diffuso (≥ 6 derivazioni) con sopraslivellamento in aVR: ischemia del tronco comune o multivasale",
        @"wellens": @"Onde T bifasiche o profondamente negative in V2–V3 (Wellens): stenosi critica della discendente anteriore prossimale",
        @"de_winter": @"Sottoslivellamento ascendente del punto J con T alte e simmetriche in V1–V6 (de Winter): equivalente di STEMI anteriore",
        @"pericarditis": @"Sopraslivellamento ST diffuso a concavità superiore con sottoslivellamento del PR; ST e PR speculari in aVR"};
    if (stF[st]) { [find addObject:stF[st]]; [thumbs addObject:@[@"st", st]]; }
    NSDictionary *bbF = @{@"rbbb": @"Blocco di branca destro: rSR' in V1, S larga in I e V6",
                          @"lbbb": @"Blocco di branca sinistro: QS in V1, R monofasica slargata in I e V6, ST discordante",
                          @"lafb": @"Emiblocco anteriore sinistro: asse oltre −45°, qR in aVL, rS in II, III e aVF",
                          @"rbbb_lafb": @"Blocco bifascicolare (BBD + emiblocco anteriore sinistro): rischio di progressione a BAV avanzato"};
    if (bbF[m.bbb]) { [find addObject:bbF[m.bbb]]; [thumbs addObject:@[@"bbb", m.bbb]]; }
    NSDictionary *avF = @{@"first": @"PR allungato e costante, ogni P condotta",
                          @"mobitz1": @"PR che si allunga progressivamente fino a una P non condotta",
                          @"mobitz2": @"P non condotte improvvise con PR costante: rischio di asistolia",
                          @"2to1": @"Una P condotta ogni due: blocco di alto grado",
                          @"high_grade": @"Due P bloccate consecutive (3:1): blocco avanzato",
                          @"third": @"Atri e ventricoli dissociati: nessuna P condotta"};
    if (avF[av]) { [find addObject:avF[av]]; [thumbs addObject:@[@"av_block", av]]; }
    NSDictionary *exF = @{@"hyperkalemia": @"Onde T alte, strette e appuntite (iperkaliemia)",
                          @"hyperkalemia_severe": @"QRS molto largo, P appiattite, T giganti: iperkaliemia grave, rischio di onda sinusoidale e arresto",
                          @"hypokalemia": @"T appiattite, onde U evidenti, ST sottoslivellato (ipokaliemia)",
                          @"long_qt": @"QT molto prolungato: rischio di torsione di punta",
                          @"lvh": @"Voltaggi alti nelle precordiali con sottoslivellamento ST e T negative a sinistra (ipertrofia ventricolare sinistra, «strain»)",
                          @"wpw": @"PR corto con onda delta e QRS slargato: preeccitazione (WPW)",
                          @"brugada": @"Sopraslivellamento ST «a tenda» ≥ 2 mm in V1–V2 con T negativa: pattern di Brugada tipo 1",
                          @"pe": @"S in I, Q e T negativa in III (S1Q3T3), T negative in V1–V4: sovraccarico del ventricolo destro",
                          @"hypothermia": @"Onde J di Osborn, bradicardia e QT lungo (ipotermia)",
                          @"low_voltage": @"Bassi voltaggi diffusi con alternanza elettrica: sospetto versamento pericardico"};
    for (NSArray *o in CtlEcgExtra()) if ([ex containsObject:o[0]] && exF[o[0]]) { [find addObject:exF[o[0]]]; [thumbs addObject:@[@"extra", o[0]]]; }
    if ([rh isEqualToString:@"atrial_flutter"]) [find insertObject:@"Onde F a dente di sega ben visibili nelle inferiori" atIndex:0];
    if ([rh isEqualToString:@"vt_pulse"]) [find insertObject:@"Tachicardia a QRS largo e regolare: TV fino a prova contraria" atIndex:0];
    if ([rh isEqualToString:@"svt"]) [find insertObject:@"Tachicardia a QRS stretto e regolare, senza onde P visibili" atIndex:0];
    if (!find.count && elec && !arrest) [find addObject:@"Nessuna alterazione acuta del tratto ST né disturbi della conduzione"];

    // ---- conclusione (in ordine di priorità)
    BOOL stemi = [st hasPrefix:@"stemi_"] || [st isEqualToString:@"de_winter"];
    NSDictionary *stName = @{@"stemi_inferior": @"STEMI inferiore", @"stemi_inferoposterior": @"STEMI infero-posteriore", @"stemi_anterior": @"STEMI anteriore",
                             @"stemi_lateral": @"STEMI laterale", @"stemi_posterior": @"STEMI posteriore", @"de_winter": @"Equivalente di STEMI anteriore (de Winter)"};
    BOOL hiAV = [@[@"mobitz2", @"2to1", @"high_grade", @"third"] containsObject:av];
    NSString *head, *concl, *advice = nil;
    if (!elec) {
        head = @"Tracciato non interpretabile";
        concl = @"Il tracciato arrivato è piatto: gli elettrodi non sono collegati. Ripetete il 12 derivazioni con gli elettrodi a posto e ritrasmettete.";
    } else if (arrest) {
        head = rName;
        concl = @"È un ritmo di arresto: non serve il referto della centrale. RCP e terapia secondo l'algoritmo ALS; dopo il ROSC registrate e trasmettete un nuovo 12 derivazioni.";
    } else if (stemi) {
        head = stName[st];
        NSString *extra = [st isEqualToString:@"stemi_inferior"] || [st isEqualToString:@"stemi_inferoposterior"] ? @" Registrate anche V4R (ventricolo destro): attenzione ai nitrati." : @"";
        if (hiAV) extra = [extra stringByAppendingString:@" C'è anche un blocco AV avanzato: piastre in posizione per il pacing transcutaneo."];
        concl = F(@"%@: indicazione a centralizzare per angioplastica primaria. Attivo l'emodinamica, portate il paziente direttamente in sala.%@", head, extra);
        advice = CtlTx12Yes;
    } else if ([st isEqualToString:@"left_main"]) {
        head = @"Ischemia del tronco comune / multivasale";
        concl = @"Sottoslivellamento diffuso con ST sopraslivellato in aVR: sospetta occlusione del tronco comune o malattia multivasale. Centralizzare: emodinamica con cardiochirurgia disponibile.";
        advice = CtlTx12Yes;
    } else if ([st isEqualToString:@"wellens"]) {
        head = @"Sindrome di Wellens";
        concl = @"Pattern di Wellens: stenosi critica della discendente anteriore, alto rischio di infarto anteriore esteso. Centralizzare in un centro con emodinamica per coronarografia urgente; niente test da sforzo.";
        advice = CtlTx12Yes;
    } else if (hiAV) {
        head = [av isEqualToString:@"third"] ? @"BAV di 3° grado" : @"Blocco AV di alto grado";
        concl = F(@"%@: indicazione alla stimolazione cardiaca. Piastre pronte per il pacing transcutaneo se peggiora; centralizzare in un ospedale con cardiologia ed elettrostimolazione.", head);
        advice = CtlTx12Yes;
    } else if ([m.bbb isEqualToString:@"lbbb"]) {
        head = @"Blocco di branca sinistro";
        concl = @"Blocco di branca sinistro: l'ischemia non si legge con certezza. Se il dolore toracico è in corso, gestitelo come uno STEMI e centralizzate; se è noto e il paziente sta bene, ospedale più vicino.";
        advice = CtlTx12Yes;
    } else if ([rh isEqualToString:@"vt_pulse"]) {
        head = @"Tachicardia ventricolare con polso";
        concl = @"TV con polso: se instabile cardioversione sincronizzata subito, se stabile amiodarone secondo protocollo. Nessuna indicazione all'angioplastica primaria: ospedale più vicino con cardiologia e terapia intensiva cardiologica.";
        advice = CtlTx12No;
    } else if ([rh isEqualToString:@"torsades"] || HAS(@"long_qt")) {
        head = [rh isEqualToString:@"torsades"] ? @"Torsione di punta" : @"QT lungo";
        concl = @"QT lungo con rischio di torsione di punta: magnesio ev, correggere potassio, sospendere i farmaci che allungano il QT, piastre in posizione. Non c'è indicazione a centralizzare: ospedale più vicino con monitoraggio.";
        advice = CtlTx12No;
    } else if (HAS(@"hyperkalemia_severe") || HAS(@"hyperkalemia")) {
        head = has && [ex containsObject:@"hyperkalemia_severe"] ? @"Iperkaliemia grave" : @"Iperkaliemia";
        concl = F(@"%@: è un problema metabolico, non coronarico. Trattamento immediato secondo protocollo (calcio ev, insulina e glucosio) e ospedale più vicino con dialisi: non centralizzare.", head);
        advice = CtlTx12No;
    } else if ([st isEqualToString:@"nstemi_depression"]) {
        head = @"Sindrome coronarica acuta senza sopraslivellamento ST";
        concl = @"Sottoslivellamento ST senza sopraslivellamento: non c'è indicazione all'angioplastica primaria. Ospedale più vicino con cardiologia; centralizzare solo se ad altissimo rischio (dolore che non passa, instabilità emodinamica, aritmie, scompenso).";
        advice = CtlTx12No;
    } else if (HAS(@"pe")) {
        head = @"Sospetta embolia polmonare";
        concl = @"Quadro da sovraccarico destro (S1Q3T3): sospetta embolia polmonare. Nessuna indicazione alla coronarografia: ospedale più vicino con angio-TC; se instabile, valutare la trombolisi.";
        advice = CtlTx12No;
    } else if ([st isEqualToString:@"pericarditis"]) {
        head = @"Pericardite acuta";
        concl = @"Sopraslivellamento diffuso con PR sottoslivellato: quadro da pericardite, non da STEMI. Non centralizzare: ospedale più vicino.";
        advice = CtlTx12No;
    } else if (HAS(@"low_voltage")) {
        head = @"Bassi voltaggi con alternanza elettrica";
        concl = @"Bassi voltaggi e alternanza elettrica: sospetto versamento pericardico con tamponamento. Ecografia appena possibile; ospedale più vicino con ecocardiografia e possibilità di pericardiocentesi.";
        advice = CtlTx12No;
    } else if (HAS(@"brugada")) {
        head = @"Pattern di Brugada tipo 1";
        concl = @"Pattern di Brugada tipo 1: rischio di aritmie maligne, non è un infarto. Non centralizzare per angioplastica; ricovero con monitoraggio, trattare la febbre, evitare i farmaci controindicati.";
        advice = CtlTx12No;
    } else if (HAS(@"hypothermia")) {
        head = @"ECG da ipotermia";
        concl = @"Onde J e bradicardia da ipotermia: riscaldamento e manipolazione delicata. Se instabile o sotto 30 °C valutare un centro con circolazione extracorporea; altrimenti ospedale più vicino.";
        advice = CtlTx12No;
    } else if ([rh isEqualToString:@"svt"]) {
        head = @"TPSV";
        concl = @"Tachicardia sopraventricolare parossistica: manovre vagali, poi adenosina secondo protocollo. Non serve centralizzare.";
        advice = CtlTx12No;
    } else if ([rh isEqualToString:@"afib"] || [rh isEqualToString:@"atrial_flutter"]) {
        head = rName;
        concl = F(@"%@ senza segni di ischemia acuta: controllo della frequenza e valutazione in ospedale. Non centralizzare.", rName);
        advice = CtlTx12No;
    } else {
        head = find.count && ![find[0] hasPrefix:@"Nessuna"] ? rName : @"ECG senza segni di ischemia acuta";
        concl = F(@"%@%@: nessuna indicazione all'angioplastica primaria. Non centralizzare: valutazione clinica nel pronto soccorso più vicino.",
                  rName, find.count && ![find[0] hasPrefix:@"Nessuna"] ? @" con alterazioni non ischemiche" : @" senza alterazioni acute");
        advice = CtlTx12No;
    }
    // il referto stampato dalla carta, se c'è (come lo leggerebbe la centrale sulla trasmissione)
    NSString *printed = Str(snap[@"headline"]);
    NSMutableArray *pl = [NSMutableArray array];
    if (printed) [pl addObject:printed];
    for (id l in [snap[@"lines"] isKindOfClass:[NSArray class]] ? snap[@"lines"] : @[]) if (Str(l)) [pl addObject:l];
    if (!pl.count && Str(fb[@"interp"]) && ![fb[@"interp"] isEqualToString:@"nessuna"]) [pl addObject:fb[@"interp"]];
    return @{@"rows": rows, @"measNote": measNote, @"findings": find, @"thumbs": thumbs, @"headline": head, @"conclusion": concl,
             @"advice": advice ?: [NSNull null], @"printed": [pl componentsJoinedByString:@" · "], @"label": Str(md[@"label"]) ?: Str(fb[@"ecg"]) ?: @""};
#undef HAS
}

// morfologia ricostruita dall'etichetta del monitor («STEMI inferiore (2,5 mm), BAV 1° grado (PR 240 ms)»): serve quando la voce
// non porta l'istantanea e lo stato del monitor è già cambiato
NSDictionary *CtlTx12MorphFromLabel(NSString *label) {
    NSString *l = [label lowercaseString] ?: @"";
    NSMutableDictionary *d = [@{@"st": @"none", @"bbb": @"none", @"av_block": @"none", @"extra": @[], @"label": label ?: @""} mutableCopy];
    NSArray *st = @[@[@"infero-posteriore", @"stemi_inferoposterior"], @[@"stemi inferiore", @"stemi_inferior"], @[@"stemi anteriore", @"stemi_anterior"],
                    @[@"stemi laterale", @"stemi_lateral"], @[@"stemi posteriore", @"stemi_posterior"], @[@"avr", @"left_main"], @[@"tronco comune", @"left_main"],
                    @[@"nstemi", @"nstemi_depression"], @[@"wellens", @"wellens"], @[@"de winter", @"de_winter"], @[@"pericardite", @"pericarditis"]];
    for (NSArray *o in st) if ([l containsString:o[0]]) { d[@"st"] = o[1]; break; }
    NSArray *bb = @[@[@"bifascicolare", @"rbbb_lafb"], @[@"branca destr", @"rbbb"], @[@"branca sinistr", @"lbbb"], @[@"emiblocco", @"lafb"]];
    for (NSArray *o in bb) if ([l containsString:o[0]]) { d[@"bbb"] = o[1]; break; }
    NSArray *av = @[@[@"3° grado", @"third"], @[@"3:1", @"high_grade"], @[@"2:1", @"2to1"], @[@"mobitz ii", @"mobitz2"], @[@"mobitz i", @"mobitz1"], @[@"wenckebach", @"mobitz1"], @[@"1° grado", @"first"]];
    for (NSArray *o in av) if ([l containsString:o[0]]) { d[@"av_block"] = o[1]; break; }
    if ([l containsString:@"giunzional"]) d[@"escape"] = @"junctional";
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"pr ([0-9]+) ms" options:0 error:NULL];
    NSTextCheckingResult *r = [re firstMatchInString:l options:0 range:NSMakeRange(0, l.length)];
    if (r) d[@"pr_ms"] = @([[l substringWithRange:[r rangeAtIndex:1]] integerValue]);
    re = [NSRegularExpression regularExpressionWithPattern:@"\\(([0-9]+(,[0-9])?) mm\\)" options:0 error:NULL];
    r = [re firstMatchInString:l options:0 range:NSMakeRange(0, l.length)];
    if (r) d[@"st_mm"] = @([[[l substringWithRange:[r rangeAtIndex:1]] stringByReplacingOccurrencesOfString:@"," withString:@"."] doubleValue]);
    NSMutableArray *ex = [NSMutableArray array];
    NSArray *xs = @[@[@"iperkaliemia grave", @"hyperkalemia_severe"], @[@"iperkaliemia", @"hyperkalemia"], @[@"ipokaliemia", @"hypokalemia"], @[@"qt lungo", @"long_qt"],
                    @[@"ipertrofia", @"lvh"], @[@"wpw", @"wpw"], @[@"brugada", @"brugada"], @[@"embolia", @"pe"], @[@"ipotermia", @"hypothermia"], @[@"bassi voltaggi", @"low_voltage"]];
    for (NSArray *o in xs) if ([l containsString:o[0]] && !([o[1] isEqualToString:@"hyperkalemia"] && [ex containsObject:@"hyperkalemia_severe"])) [ex addObject:o[1]];
    d[@"extra"] = ex;
    return d;
}

#pragma mark - Responso a schermo

@interface CtlTx12Report () <UITextFieldDelegate>
@end

@implementation CtlTx12Report {
    UIView *_card; UITextField *_note; CGFloat _cardY; BOOL _downOutside;
}

static UILabel *Wrap(CGRect f, NSString *t, CGFloat size, BOOL bold, UIColor *c) {
    UILabel *l = CtlLabel(f, t, size, bold, c); l.numberOfLines = 0;
    CGSize s = [l sizeThatFits:CGSizeMake(f.size.width, CGFLOAT_MAX)];
    l.frame = CGRectMake(f.origin.x, f.origin.y, f.size.width, ceil(s.height));
    return l;
}

- (instancetype)initWithAnalysis:(NSDictionary *)a subtitle:(NSString *)sub source:(NSString *)source {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, CTL_W, CTL_H)])) return nil;
    self.backgroundColor = CTL_SCRIM(0.62);
    self.accessibilityIdentifier = @"tx12.report";
    // 05/12 (revisione 2): gerarchia = 1) RESPONSO in alto (è ciò che l'istruttore legge e decide), 2) sotto in due colonne
    // MISURE | REPERTI con le miniature grandi e il referto stampato (niente metà destra vuota), 3) la risposta nel piede.
    // La scheda è alta quanto il contenuto (al massimo 712, oltre scorre).
    CGFloat W = 860, headH = 71, footH = 150, maxH = 712;
    __weak CtlTx12Report *me = self;
    UIScrollView *sc = [[CtlScrollView alloc] initWithFrame:CGRectMake(0, headH, W, 100)]; sc.alwaysBounceVertical = NO;
    CGFloat lx = 24, y = 16;
    BOOL yes = [a[@"advice"] isEqual:CtlTx12Yes];
    UIColor *vc = yes ? CTL_ORANGE : CTL_GREEN;
    UIView *vb = [[UIView alloc] initWithFrame:CGRectMake(lx, y, W - 48, 60)]; vb.backgroundColor = [vc colorWithAlphaComponent:0.13]; vb.layer.cornerRadius = 10;
    vb.layer.borderWidth = 1.5; vb.layer.borderColor = [vc colorWithAlphaComponent:0.7].CGColor; [sc addSubview:vb];
    UIView *vs = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 5, 60)]; vs.backgroundColor = vc; [vb addSubview:vs]; vb.clipsToBounds = YES;
    [vb addSubview:CtlLabel(CGRectMake(20, 12, W - 88, 15), @"RESPONSO DELLA CENTRALE · CARDIOLOGO AL TELEFONO", 11, YES, vc)];
    UILabel *hd = Wrap(CGRectMake(20, 32, W - 88, 24), a[@"headline"], 20, YES, CTL_INK); [vb addSubview:hd];
    UILabel *cc = Wrap(CGRectMake(20, CGRectGetMaxY(hd.frame) + 4, W - 88, 20), a[@"conclusion"], 15, NO, CTL_INK); cc.accessibilityIdentifier = @"tx12.conclusion"; [vb addSubview:cc];
    UILabel *dis = Wrap(CGRectMake(20, CGRectGetMaxY(cc.frame) + 8, W - 88, 14), [@"Responso simulato per la formazione: non è un referto medico. " stringByAppendingString:source ?: @""], 11.5, NO, CTL_T(CTL_INK2, CTL_INK3));
    [vb addSubview:dis];
    vb.frame = CGRectMake(lx, y, W - 48, CGRectGetMaxY(dis.frame) + 14); vs.frame = CGRectMake(0, 0, 5, vb.frame.size.height);
    y = CGRectGetMaxY(vb.frame) + 20;
    // colonne: misure a sinistra, reperti + miniature + referto stampato a destra
    CGFloat lw = 360, rx = lx + lw + 28, rw = W - rx - 24;
    UIView *colSep = [[UIView alloc] initWithFrame:CGRectMake(lx + lw + 13, y, 1, 10)]; colSep.backgroundColor = CTL_LINE; [sc addSubview:colSep];
    [sc addSubview:CtlLabel(CGRectMake(lx, y, lw, 15), @"MISURE", 11, YES, CTL_INK2)];
    CGFloat ly = y + 24;
    for (NSArray *r in a[@"rows"]) {
        [sc addSubview:CtlLabel(CGRectMake(lx, ly + 1, 104, 18), r[0], 13, NO, CTL_INK2)];
        UILabel *v = Wrap(CGRectMake(lx + 110, ly, lw - 110, 20), r[1], 15, YES, CTL_INK); [sc addSubview:v];
        ly += MAX(26, v.frame.size.height + 8);
    }
    if ([a[@"measNote"] length]) { UILabel *n = Wrap(CGRectMake(lx, ly + 2, lw, 16), a[@"measNote"], 11.5, NO, CTL_INK3); [sc addSubview:n]; ly = CGRectGetMaxY(n.frame); }
    [sc addSubview:CtlLabel(CGRectMake(rx, y, rw, 15), @"REPERTI", 11, YES, CTL_INK2)];
    CGFloat ry = y + 24;
    for (NSString *f in a[@"findings"]) {
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(rx, ry + 7, 6, 6)]; dot.backgroundColor = CTL_TINT; dot.layer.cornerRadius = 3; [sc addSubview:dot];
        UILabel *l = Wrap(CGRectMake(rx + 14, ry, rw - 14, 20), f, 14, NO, CTL_INK); [sc addSubview:l];
        ry = CGRectGetMaxY(l.frame) + 8;
    }
    NSMutableArray *th = [NSMutableArray array];
    for (NSArray *t in a[@"thumbs"]) if (CtlEcgThumb(t[0], t[1], 100, 40).image) [th addObject:t];
    if (th.count) {
        ry += 4;
        // una miniatura: tutta la colonna (leggibile); più miniature: due per riga
        BOOL one = th.count == 1;
        CGFloat tw = one ? rw : floor((rw - 10) / 2), thH = one ? 120 : 92; NSUInteger i = 0;
        for (NSArray *t in th) {
            CtlEcgThumbSpec *sp = CtlEcgThumb(t[0], t[1], tw - 8, thH - 8);
            CGFloat tx = rx + (i % 2) * (tw + 10), ty = ry + (one ? 0 : (i / 2) * (thH + 8));
            UIView *box = [[UIView alloc] initWithFrame:CGRectMake(tx, ty, tw, thH)]; box.backgroundColor = CTL_CARD2; box.layer.cornerRadius = 8; box.clipsToBounds = YES;
            UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(4, 4, tw - 8, thH - 8)]; iv.image = sp.image; [box addSubview:iv];
            for (NSArray *lb in sp.labels) {
                UILabel *s = CtlLabel(CGRectMake(4 + [lb[1] doubleValue] * (tw - 8) - 20, 4, 40, 13), lb[0], 10, YES, CTL_INK2); s.textAlignment = NSTextAlignmentCenter; [box addSubview:s];
            }
            NSArray *list = [t[0] isEqualToString:@"st"] ? CtlEcgST() : ([t[0] isEqualToString:@"bbb"] ? CtlEcgBBB() : ([t[0] isEqualToString:@"av_block"] ? CtlEcgAV() : CtlEcgExtra()));
            NSString *nm = @""; for (NSArray *o in list) if ([o[0] isEqualToString:t[1]]) nm = o[1];
            UILabel *cap = CtlLabel(CGRectMake(6, thH - 18, tw - 12, 15), nm, 10.5, YES, CTL_INK); cap.textAlignment = NSTextAlignmentRight;
            cap.adjustsFontSizeToFitWidth = YES; cap.minimumScaleFactor = 0.8; cap.shadowColor = CTL_T([UIColor blackColor], [UIColor whiteColor]); cap.shadowOffset = CGSizeMake(0, 1); [box addSubview:cap];
            [sc addSubview:box]; i++;
        }
        ry += one ? thH + 8 : ((i + 1) / 2) * (thH + 8);
    }
    if ([a[@"printed"] length]) {
        [sc addSubview:CtlLabel(CGRectMake(rx, ry + 8, rw, 15), @"REFERTO STAMPATO SULLA CARTA", 11, YES, CTL_INK2)];
        UILabel *p = Wrap(CGRectMake(rx, ry + 28, rw, 18), a[@"printed"], 13, NO, CTL_INK); [sc addSubview:p]; ry = CGRectGetMaxY(p.frame);
    }
    CGFloat bottom = MAX(ly, ry);
    colSep.frame = CGRectMake(lx + lw + 13, y, 1, bottom - y);
    CGFloat contentH = bottom + 20;
    CGFloat H = MIN(maxH, headH + contentH + footH);
    sc.frame = CGRectMake(0, headH, W, H - headH - footH); sc.contentSize = CGSizeMake(W, contentH);
    sc.alwaysBounceVertical = contentH > sc.frame.size.height;

    _cardY = floor((CTL_H - H) / 2);
    _card = CtlCard(CGRectMake(floor((CTL_W - W) / 2), _cardY, W, H)); _card.layer.borderWidth = CTL_T(1.5, 0); _card.layer.borderColor = [CTL_TINT colorWithAlphaComponent:0.6].CGColor;
    _card.clipsToBounds = YES;
    [self addSubview:_card];
    // intestazione
    [_card addSubview:CtlLabel(CGRectMake(24, 14, W - 300, 30), @"Analisi dell'ECG trasmesso", 22, YES, CTL_INK)];
    UILabel *sl = CtlLabel(CGRectMake(24, 44, W - 220, 18), sub, 13, NO, CTL_INK2); sl.adjustsFontSizeToFitWidth = YES; sl.minimumScaleFactor = 0.8; [_card addSubview:sl];
    UILabel *pill = CtlPill(@"Simulazione", CTL_AMBER); CGSize ps = [pill sizeThatFits:CGSizeMake(200, 20)];
    pill.frame = CGRectMake(W - 24 - 104 - 12 - ps.width - 16, 23, ps.width + 16, 22); [_card addSubview:pill];
    CtlButton *cl = [CtlButton buttonWithTitle:@"Chiudi" style:CtlButtonQuiet color:nil frame:CGRectMake(W - 24 - 104, 14, 104, 40) target:nil action:NULL];
    cl.titleLabel.font = [UIFont boldSystemFontOfSize:CtlFS(15)]; cl.maxLines = 1; cl.accessibilityIdentifier = @"tx12.close"; cl.onTap = ^{ [me close]; };
    [_card addSubview:cl];
    UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0, 70, W, 1)]; sep.backgroundColor = CTL_LINE; [_card addSubview:sep];
    [_card addSubview:sc];

    // risposta: indicazione libera facoltativa + le due decisioni. Tasti uguali (alti 52, due righe fisse): la seconda riga dice
    // «consigliato dal responso» / «contro il responso», così il testo dei due tasti resta centrato e allineato
    UIView *ft = [[UIView alloc] initWithFrame:CGRectMake(0, H - footH, W, footH)]; ft.backgroundColor = CTL_CARD2; [_card addSubview:ft];
    UIView *s2 = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 1)]; s2.backgroundColor = CTL_LINE; [ft addSubview:s2];
    [ft addSubview:CtlLabel(CGRectMake(24, 14, W - 48, 15), @"RISPONDI COME CENTRALE · compare sul monitor dei partecipanti e nel registro", 11, YES, CTL_INK2)];
    _note = [[UITextField alloc] initWithFrame:CGRectMake(24, 34, W - 48, 42)];
    _note.backgroundColor = CTL_CARD; _note.textColor = CTL_INK; _note.font = [UIFont systemFontOfSize:CtlFS(16)]; _note.layer.cornerRadius = 8;
    _note.layer.borderWidth = 1; _note.layer.borderColor = CTL_HAIR(0.15).CGColor; _note.keyboardAppearance = CTL_KEYBOARD;
    _note.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 40)]; _note.leftViewMode = UITextFieldViewModeAlways;
    _note.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Indicazione per l'equipaggio (facoltativa), es. emodinamica allertata" attributes:@{NSForegroundColorAttributeName: CTL_INK3}];
    _note.autocapitalizationType = UITextAutocapitalizationTypeSentences; _note.returnKeyType = UIReturnKeyDone; _note.delegate = self;
    // 05/12: sull'iPad mini 1 i suggerimenti e la correzione automatica rallentano ogni battuta: spenti (testo breve per l'equipaggio)
    if (!CtlTypeOld) { _note.autocorrectionType = UITextAutocorrectionTypeNo; _note.spellCheckingType = UITextSpellCheckingTypeNo; }
    _note.accessibilityIdentifier = @"tx12.note"; [ft addSubview:_note];
    CGFloat bw = floor((W - 48 - 12) / 2);
    NSArray *ds = @[CtlTx12Yes, CtlTx12No];
    for (NSUInteger i = 0; i < 2; i++) {
        BOOL rec = [a[@"advice"] isEqual:ds[i]];
        CtlButton *b = [CtlButton buttonWithTitle:@"" style:rec ? CtlButtonFilled : CtlButtonTinted color:CTL_TINT frame:CGRectMake(24 + i * (bw + 12), 86, bw, 52) target:nil action:NULL];
        b.accessibilityIdentifier = i == 0 ? @"tx12.yes" : @"tx12.no";
        UIColor *ink = rec ? CTL_ON_DARK : CtlReadable(CTL_INFO_BTN, CtlLight ? CtlWash(CTL_TINT, 0.12) : CtlOver(CTL_TINT, 0.18, CTL_CARD2), 4.6);
        BOOL any = [ds containsObject:a[@"advice"] ?: @""];          // senza consiglio (responso incerto) una riga sola, centrata
        UILabel *t1 = CtlLabel(CGRectMake(8, any ? 8 : 16, bw - 16, 20), ds[i], 16, YES, ink); t1.textAlignment = NSTextAlignmentCenter;
        t1.adjustsFontSizeToFitWidth = YES; t1.minimumScaleFactor = 0.85; t1.userInteractionEnabled = NO; [b addSubview:t1];
        UILabel *t2 = CtlLabel(CGRectMake(8, 30, bw - 16, 14), rec ? @"✓ CONSIGLIATO DAL RESPONSO" : @"CONTRO IL RESPONSO", 10, YES, rec ? CTL_ON_DARK : CtlReadable(CTL_T(CTL_INK3, CTL_INK2), CtlLight ? CtlWash(CTL_TINT, 0.12) : CtlOver(CTL_TINT, 0.18, CTL_CARD2), 4.6));
        t2.textAlignment = NSTextAlignmentCenter; t2.userInteractionEnabled = NO; t2.hidden = !any; [b addSubview:t2];
        NSString *d = ds[i];
        b.onTap = ^{ [me reply:d]; };
        [ft addSubview:b];
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(kb:) name:UIKeyboardWillChangeFrameNotification object:nil];
    return self;
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }
- (BOOL)textFieldShouldReturn:(UITextField *)tf { [tf resignFirstResponder]; return YES; }
// con la tastiera aperta la scheda sale: la riga della risposta resta sopra la tastiera
- (void)kb:(NSNotification *)n {
    CGRect kf = [self convertRect:[n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil];
    CGFloat top = MIN(CTL_H, kf.origin.y);
    CGRect f = _card.frame;
    f.origin.y = top >= CTL_H - 1 ? _cardY : MIN(_cardY, top - f.size.height - 8);
    [UIView animateWithDuration:0.25 animations:^{ self->_card.frame = f; }];
}
- (void)reply:(NSString *)d {
    NSString *t = [_note.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    [_note resignFirstResponder];
    void (^cb)(NSString *, NSString *) = self.onReply;
    [self close];
    if (cb) cb(d, t);
}
- (UITextField *)noteField { return _note; }
- (void)debugReply:(NSString *)decision note:(NSString *)note { _note.text = note; [self reply:decision]; }
- (void)openIn:(UIView *)host { [host addSubview:self]; [host bringSubviewToFront:self]; }
- (void)close { if (!self.superview) return; [_note resignFirstResponder]; [self removeFromSuperview]; if (self.onClose) self.onClose(); }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { _downOutside = !CGRectContainsPoint(_card.frame, [touches.anyObject locationInView:self]); }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_downOutside && !CGRectContainsPoint(_card.frame, [touches.anyObject locationInView:self])) { if (_note.isFirstResponder) [_note resignFirstResponder]; else [self close]; }
    _downOutside = NO;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { _downOutside = NO; }
@end
