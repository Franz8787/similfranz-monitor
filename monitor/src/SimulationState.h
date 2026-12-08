// Portato da core-state/.../SimulationState.kt + SimulationStateSnapshot.kt (cuore Android) — back-port 04/12/2026
// SimulaFranz_Monitor — modello clinico SIMULATO (nessun dato reale).
// Foundation pura: compilabile e testabile anche su macOS (tests/).
// Thread-safe: tutti gli accessi sono serializzati con @synchronized.
// Implementazione: SimulationStateSnapshot.m (costanti, SLDefibInfo, SLSnapshot, guasti, tempi per layout: come
// SimulationStateSnapshot.kt) e SimulationState.m (+ categorie SimulationState+*.m, ivar condivise in
// SimulationState+Private.h).

#import <Foundation/Foundation.h>

@class SLOnsetPlan, SLEcgMorph, SLAlarmGate, SLStateEvent;

// Ritmi supportati (valori stringa usati dall'API)
extern NSString *const SLRhythmSinus;              // "sinus"
extern NSString *const SLRhythmSinusTachycardia;   // "sinus_tachycardia"
extern NSString *const SLRhythmSinusBradycardia;   // "sinus_bradycardia"
extern NSString *const SLRhythmAtrialFibrillation; // "afib"
extern NSString *const SLRhythmVentricularTachy;   // "vt"        TV senza polso
extern NSString *const SLRhythmVentricularTachyPulse; // "vt_pulse" TV con polso
extern NSString *const SLRhythmVentricularFib;     // "vf"
extern NSString *const SLRhythmAsystole;           // "asystole"
extern NSString *const SLRhythmPEA;                // "pea"
// 05/12: aritmie nuove (ADENOSINA_TPSV_FLUTTER.md in INVENTARIO_porting)
extern NSString *const SLRhythmSVT;                // "svt"            TPSV da rientro (QRS stretto regolare)
extern NSString *const SLRhythmAtrialFlutter;      // "atrial_flutter" flutter atriale tipico (onde F a dente di sega)
extern NSString *const SLRhythmTorsades;           // "torsades"       torsione di punta (TV polimorfa, senza polso)

// Sensori collegabili al "paziente" (valori stringa usati dall'API)
extern NSString *const SLSensorECG;     // "ecg"   elettrodi ECG
extern NSString *const SLSensorSpO2;    // "spo2"  sonda saturimetrica
extern NSString *const SLSensorNIBP;    // "nibp"  bracciale
extern NSString *const SLSensorEtCO2;   // "etco2" sensore/linea capnografia
extern NSString *const SLSensorART;     // "art"   trasduttore pressione arteriosa cruenta
extern NSString *const SLSensorTemp;    // "temp"  sonda di temperatura
extern NSString *const SLSensorPads;    // "pads"  piastre adesive del defibrillatore
extern NSString *const SLSensorOxi;     // "oxi"   sensore a dito del saturimetro palmare (SimulaFranz_Saturimetro)
extern NSString *const SLSensorCVP;     // "cvp"   ANDROID (funzioni mancanti 22/11, IN-13): trasduttore della pressione venosa centrale
extern NSString *const SLSensorTemp2;   // "temp2" ANDROID (funzioni mancanti 22/11, IN-13): sonda di temperatura centrale

// Notifica del volume del tablet (comando set_tablet_volume / reportTabletVolume:). Postata FUORI dal lock, sulla main
// queue. userInfo: @{@"percent": @(0..100)}. La UI (SoundEngine/MonitorViewController) la ascolta; il cuore non tocca l'audio.
extern NSString *const SLTabletVolumeNotification;

// Defibrillatore (cassetto sotto il monitor)
typedef NS_ENUM(NSInteger, SLDefibMode) { SLDefibOff = 0, SLDefibAED, SLDefibManual, SLDefibPacer };
typedef NS_ENUM(NSInteger, SLDefibCharge) { SLChargeNone = 0, SLChargeCharging, SLChargeReady };
// Fasi del DAE (semiautomatico)
typedef NS_ENUM(NSInteger, SLAedPhase) {
    SLAedPads = 0,      // "applicare le piastre"
    SLAedAnalyzing,     // analisi del ritmo (non toccare il paziente)
    SLAedCharging,      // shock consigliato, carica in corso
    SLAedReady,         // premere il pulsante shock
    SLAedCPR            // RCP per N secondi, poi nuova analisi
};

typedef NS_ENUM(NSInteger, SLNibpStatus) {
    SLNibpIdle = 0,
    SLNibpMeasuring,
    SLNibpComplete,
    SLNibpError
};

// Fasi del ciclo NIBP simulato (solo software: nessuna pompa reale)
typedef NS_ENUM(NSInteger, SLNibpPhase) {
    SLNibpPhaseNone = 0,
    SLNibpPhaseInflating,   // pompa in funzione
    SLNibpPhaseDeflating,   // sgonfiaggio a gradini (valvola)
    SLNibpPhaseDumping,     // scarico finale rapido
    SLNibpPhaseDone
};

// Defibrillatore: tempi (s)
static const double kAedAnalysisTime = 8.0;          // analisi del ritmo del DAE
static const double kAedReadyTimeout = 60.0;         // DAE carico: se non si preme SHOCK entro 60 s, carica annullata
static const double kManualReadyTimeout = 60.0;      // manuale carico: scarica interna dopo 60 s (come diversi defibrillatori)
static inline double SLChargeTime(NSInteger j) { return 1.0 + j * 0.02; }   // 150 J ~4 s, 200 J ~5 s

// ANDROID (funzioni 21/11): TEMPI DEL DAE PER LAYOUT, in un solo punto (vedi SimulationStateSnapshot.m)
@interface SLLayoutTiming : NSObject
@property (nonatomic, readonly) double analysisS;            // durata dell'analisi del ritmo
@property (nonatomic, readonly) double aedReadyTimeoutS;     // DAE carico senza SHOCK: carica annullata
@property (nonatomic, readonly) double manualReadyTimeoutS;  // manuale carico senza SHOCK: scarica interna
@property (nonatomic, readonly) double motionRepeatS;        // ripetizione di «Movimento rilevato»
@property (nonatomic, readonly) double padsPoorRepeatS;      // ripetizione di «Controllare le piastre»
@property (nonatomic, readonly) double cprFeedbackRepeatS;   // ripetizione dei consigli sulla RCP
@property (nonatomic, readonly) BOOL realAwaitAnalyze;       // device_realism: il DAE non analizza da solo, chiede «Premere ANALIZZA»
@property (nonatomic, readonly) double realAnalyzeRepeatS;   // device_realism: ripetizione di «Premere ANALIZZA»
@property (nonatomic, readonly) double realMotionMaxDelayS;  // device_realism: ritardo massimo dell'analisi per movimento (0 = nessun limite)
- (instancetype)initWithAnalysisS:(double)analysisS aedReadyTimeoutS:(double)aedReadyTimeoutS manualReadyTimeoutS:(double)manualReadyTimeoutS
                    motionRepeatS:(double)motionRepeatS padsPoorRepeatS:(double)padsPoorRepeatS cprFeedbackRepeatS:(double)cprFeedbackRepeatS
                 realAwaitAnalyze:(BOOL)realAwaitAnalyze realAnalyzeRepeatS:(double)realAnalyzeRepeatS realMotionMaxDelayS:(double)realMotionMaxDelayS;
@end
FOUNDATION_EXPORT SLLayoutTiming *SLLayoutTimingFor(NSString *layout);

// ANDROID (funzioni 21/11): allarmi tecnici simulati (distrattori) e testo mostrato
FOUNDATION_EXPORT NSArray<NSString *> *SLTechnicalAlarmKinds(void);
FOUNDATION_EXPORT NSString *SLTechnicalAlarmText(NSString *kind);

// ANDROID (guasti 22/11) — malfunzionamenti simulati del dispositivo (RICERCA_MALFUNZIONAMENTI_DAE.md, cap. 4)
FOUNDATION_EXPORT NSArray<NSString *> *SLDeviceFaultKinds(void);
FOUNDATION_EXPORT NSArray<NSString *> *SLDeviceFaultBattery(void);     // esclusivi
static const NSInteger kBatteryLowShocks = 6;          // battery_low: scariche garantite, poi passa a battery_replace
static const NSInteger kBatteryReplaceShocks = 2;      // battery_replace: scariche possibili, poi la carica fallisce
static const double kBatteryReplaceShutdownS = 180.0;  // battery_replace: dopo 3 min acceso si spegne
static const double kFaultSelfTestS = 3.0;             // autotest breve dopo la sostituzione della batteria (spia gialla)
static const double kFaultVoiceRepeatS = 30.0;         // «Unità guasta…» ripetuto finché il dispositivo resta acceso
FOUNDATION_EXPORT NSString *SLDeviceFaultName(NSString *kind);   // nome (registro, controller)
FOUNDATION_EXPORT NSString *SLDeviceFaultFix(NSString *kind);    // azione reale che lo risolve
FOUNDATION_EXPORT BOOL SLDeviceFaultApplies(NSString *layout, NSString *kind);
FOUNDATION_EXPORT NSString *SLDeviceFaultVoice(NSString *layout, NSString *key);
FOUNDATION_EXPORT NSString *SLDeviceFaultScreen(NSString *layout, NSString *key);

// Range di validazione (valori simulati)
static const NSInteger kHRMin = 0,    kHRMax = 300;
static const NSInteger kSpO2Min = 0,  kSpO2Max = 100;
static const NSInteger kRRMin = 0,    kRRMax = 60;
static const NSInteger kEtCO2Min = 0, kEtCO2Max = 150;
static const double kArtMsfp = 15.0;   // ANDROID (ART RCP 22/11): pressione di riempimento sistemico in arresto senza compressioni (mmHg)
static const NSInteger kSysMin = 0,   kSysMax = 300;
static const NSInteger kDiaMin = 0,   kDiaMax = 200;

// Profilo NIBP (oscillometrico simulato)
static const double kNibpStep = 8.0;        // mmHg per gradino
static const double kNibpStepTime = 1.1;    // s per gradino
static const double kNibpDumpTime = 1.6;    // s scarico finale
static const double kNibpLeakTime = 5.0;    // s di tentativo con bracciale non collegato

// lround di C: arrotonda al più vicino, i mezzi lontano dallo zero
static inline NSInteger SLLround(double d) { return (NSInteger)(d < 0 ? -floor(-d + 0.5) : floor(d + 0.5)); }
FOUNDATION_EXPORT NSString *SLSiteSide(id site);              // "upper_arm_r" -> "r"; nil se centrale
FOUNDATION_EXPORT NSString *SLDefaultSite(NSString *sensor);  // posizione di serie del sensore
FOUNDATION_EXPORT BOOL SLArmArterySite(id site);              // radiale/ulnare/brachiale

// Stato del defibrillatore nell'istantanea (immutabile)
@interface SLDefibInfo : NSObject
@property (nonatomic, readonly) SLDefibMode mode;
@property (nonatomic, readonly) BOOL padsConnected;
@property (nonatomic, readonly) NSInteger energy;              // J selezionati (manuale) o del DAE
@property (nonatomic, readonly) SLDefibCharge charge;
@property (nonatomic, readonly) double chargeProgress;        // 0..1 durante la carica
@property (nonatomic, readonly) NSInteger chargedEnergy;
@property (nonatomic, readonly) BOOL sync;
@property (nonatomic, readonly) BOOL syncPending;              // shock sincronizzato in attesa dell'onda R
@property (nonatomic, readonly) NSTimeInterval syncPendingSince;
@property (nonatomic, readonly) SLAedPhase aedPhase;
@property (nonatomic, readonly) NSInteger aedRemaining;        // s rimanenti della fase (RCP, analisi)
@property (nonatomic, readonly) BOOL aedShockAdvised;
@property (nonatomic, readonly, copy) NSString *message;       // messaggio sul display (italiano)
@property (nonatomic, readonly) NSUInteger promptSeq;          // cambia a ogni nuovo messaggio vocale
@property (nonatomic, readonly, copy) NSString *voicePrompt;   // testo da pronunciare (DAE), nil = nessuno
@property (nonatomic, readonly) NSInteger chargeRefusedSeq;    // ANDROID (suoni 25/11): cresce a ogni CARICA rifiutata per piastre non collegate
@property (nonatomic, readonly) NSInteger shockCount;
@property (nonatomic, readonly) NSTimeInterval lastShockAt;     // 0 = nessuno (clock del modello)
@property (nonatomic, readonly) NSInteger lastShockEnergy;
@property (nonatomic, readonly) BOOL lastShockSynced;
@property (nonatomic, readonly) NSTimeInterval sessionStart;    // accensione del defibrillatore
// pacing
@property (nonatomic, readonly) NSInteger paceRate, paceOutput;  // ppm, mA
@property (nonatomic, readonly) BOOL paceDemand, paceRunning;
@property (nonatomic, readonly) BOOL pacePaused;                 // PAUSE tenuto premuto: stimola al 25% della frequenza
@property (nonatomic, readonly) NSInteger paceSetRate;           // frequenza impostata (paceRate = effettiva)
@property (nonatomic, readonly) BOOL paceLeadsOff;               // alcuni dispositivi: demand senza elettrodi ECG -> non-demand
@property (nonatomic, readonly) BOOL paceActive;                 // stimola davvero (piastre ok, non inibito)
@property (nonatomic, readonly) BOOL paceCapture;                // cattura elettrica
@property (nonatomic, readonly) BOOL paceMechanical;             // cattura meccanica (polso)
@property (nonatomic, readonly) BOOL voiceEnabled;
// ANDROID (funzioni 21/11)
@property (nonatomic, readonly) BOOL padsCable;                  // cavo delle piastre collegato al dispositivo
@property (nonatomic, readonly) BOOL padsApplied;                // piastre sul paziente (padsConnected = piastre E cavo)
@property (nonatomic, readonly) BOOL padsPediatric;              // placche pediatriche
@property (nonatomic, readonly) BOOL aedChildMode;               // DAE in modalità bambino
@property (nonatomic, readonly) NSInteger aedEffectiveEnergy;    // J che il DAE caricherà davvero (pediatrica se placche ped./bambino)
@property (nonatomic, readonly) BOOL aedAwaitingAnalyze;         // device_realism: il DAE aspetta il tasto ANALIZZA
@property (nonatomic, readonly) BOOL syncMarkers;                // marker di sincronizzazione sul QRS visibili
@property (nonatomic, readonly) BOOL paceFalseCapture;           // falsa cattura: spike sopra soglia ma nessuna cattura
@property (nonatomic, readonly, copy) NSArray<NSDictionary *> *events;   // registro eventi {time, elapsed, text, instructor, seq}
@end

// Istantanea immutabile dello stato, usata da UI, suoni e waveform senza lock.
@interface SLSnapshot : NSObject
@property (nonatomic, readonly) NSUInteger revision;
@property (nonatomic, readonly, copy) NSString *rhythm;
@property (nonatomic, readonly) NSInteger heartRate;      // FC impostata (ritmo)
@property (nonatomic, readonly) NSInteger spo2;
@property (nonatomic, readonly) BOOL spo2SignalValid;
@property (nonatomic, readonly) NSInteger respRate;
@property (nonatomic, readonly) NSInteger etco2;
@property (nonatomic, readonly) NSInteger systolic;       // PA "vera" del paziente simulato
@property (nonatomic, readonly) NSInteger diastolic;
// sensori
@property (nonatomic, readonly) BOOL ecgConnected, spo2Connected, nibpConnected, etco2Connected, artConnected;
@property (nonatomic, readonly) BOOL tempConnected, padsConnected;
// ANDROID (difetti clinici 22/11, IN-01/IN-02): allarme tecnico «sensore staccato» SOLO se quel sensore era in uso in
// questa sessione o se l'istruttore lo simula (set_technical_alarm)
@property (nonatomic, readonly) BOOL ecgLeadsOffAlarm, spo2ProbeOffAlarm, artLineOffAlarm;
@property (nonatomic, readonly) BOOL peaNarrow;           // ANDROID (EF-03): PEA a complessi stretti con P
// ANDROID (perfusione 22/11): perfusione periferica dalla PAM (1 = piena), indice di perfusione (PI %), segnale SpO2 debole
@property (nonatomic, readonly) double perfusionFraction;
@property (nonatomic, readonly) double perfusionIndex;
@property (nonatomic, readonly) BOOL spo2WeakSignal;
// Saturimetro palmare (secondo dispositivo, iPod touch): sensore a dito, tempo dal collegamento, bracciale sullo stesso braccio
@property (nonatomic, readonly) BOOL oxiConnected, oxiCuffOccluded, oxiPower, oxiOnline;
@property (nonatomic, readonly) NSTimeInterval oxiSensorSince;        // secondi dal collegamento del sensore (-1 = scollegato)
@property (nonatomic, readonly) NSInteger oxiVolume, oxiMutedRemaining;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSNumber *> *oxiLimits;   // spo2_low, spo2_high, pr_low, pr_high
// posizione dei sensori sul paziente (es. nibp -> "upper_arm_r", spo2 -> "finger_l2"); solo per i controller
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *sensorSites;
@property (nonatomic, readonly) BOOL spo2SignalSetting;     // impostazione dell'istruttore (spo2SignalValid include l'occlusione)
@property (nonatomic, readonly) BOOL spo2CuffOccluded;      // bracciale NIBP in misura sullo stesso braccio della sonda SpO2
@property (nonatomic, readonly) BOOL artCuffOccluded;       // linea arteriosa a valle del bracciale in misura
// SpO2: acquisizione dopo il collegamento della sonda (ritardo impostabile) e bassa perfusione forzata
@property (nonatomic, readonly) NSInteger spo2DelaySec;
@property (nonatomic, readonly) BOOL spo2Searching;       // prima metà del ritardo: niente onda, "ricerca"
@property (nonatomic, readonly) BOOL spo2Acquiring;       // valore non ancora mostrato
@property (nonatomic, readonly) BOOL spo2LowPerfusionFlag;
@property (nonatomic, readonly) NSInteger patientMotion;            // movimenti del paziente: 0 no, 1 lievi, 2 marcati (artefatti)
@property (nonatomic, readonly) NSInteger patientMotionRemaining;   // secondi rimanenti (0 = finché non viene fermato)
@property (nonatomic, readonly) BOOL operatorTouch;                 // un operatore sta toccando il paziente (PUSH dal controller)
// temperatura (decimi di °C) e refill capillare (decimi di secondo)
@property (nonatomic, readonly) NSInteger temperatureTenths;
@property (nonatomic, readonly) NSInteger crtTenths;
@property (nonatomic, readonly) NSInteger crtAssessSeq;           // cresce a ogni "fai valutare il refill" dell'istruttore
@property (nonatomic, readonly) BOOL crtEnabled;                 // refill visibile sul monitor (disattivabile)
@property (nonatomic, readonly, copy) NSString *layout;          // "generic_icu" | "extrah" | "dae" | ...
@property (nonatomic, readonly) BOOL devicePowered;               // monitor/defibrillatore acceso (stato condiviso tra i layout)
// defibrillatore
@property (nonatomic, readonly, strong) SLDefibInfo *defib;
// NIBP
@property (nonatomic, readonly) SLNibpStatus nibpStatus;
@property (nonatomic, readonly, copy) NSString *nibpError;       // nil, "cuff", "no_pulse", "motion"
@property (nonatomic, readonly) NSInteger nibpLastSystolic;      // -1 = nessuna misura
@property (nonatomic, readonly) NSInteger nibpLastDiastolic;
@property (nonatomic, readonly) NSTimeInterval nibpStartedAt;
@property (nonatomic, readonly) NSDate *nibpMeasuredAt;
// audio / allarmi
@property (nonatomic, readonly) BOOL alarmsMuted;
@property (nonatomic, readonly) NSInteger alarmsMutedRemaining;   // secondi al ritorno degli allarmi
@property (nonatomic, readonly) BOOL qrsBeepEnabled;
@property (nonatomic, readonly) NSInteger tabletVolume;          // ANDROID (guscio 25/11): volume di sistema del tablet, percento (-1 = ignoto)
@property (nonatomic, readonly) NSInteger tabletVolumeSeq;       // cresce a ogni comando set_tablet_volume
@property (nonatomic, readonly) NSInteger volume;                // 0..100
@property (nonatomic, readonly) BOOL simulationRunning;
@property (nonatomic, readonly) NSTimeInterval scenarioTime;     // secondi di scenario (esclude le pause; 0 dopo reset)
// limiti di allarme (chiavi: hr_low, hr_high, spo2_low, rr_low, rr_high, etco2_low, etco2_high, sys_low, sys_high
// + limiti nuovi SLExtraLimitDefaults) -> NSNumber
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSNumber *> *alarmLimits;
- (NSInteger)limit:(NSString *)key;
// allarme attivo per parametro (hr, spo2, art, nibp, rr, etco2, temp): se NO non dà allarmi di limite
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSNumber *> *alarmEnabled;
- (BOOL)alarmOn:(NSString *)param;
// NIBP automatica: intervallo in minuti (0 = spenta) e istante della prossima misura
@property (nonatomic, readonly) NSInteger nibpIntervalMin;
@property (nonatomic, readonly) NSTimeInterval nibpNextAt;
// reazioni automatiche (arresto -> SpO2/FR/EtCO2 a 0; ROSC -> recupero)
@property (nonatomic, readonly) BOOL autoPhysiology;
@property (nonatomic, readonly) BOOL cprActive;                  // RCP (compressioni toraciche) in corso
@property (nonatomic, readonly, copy) NSString *cprRateQuality;  // ANDROID (21/11): ok | slow | fast
@property (nonatomic, readonly, copy) NSString *cprDepthQuality; // ANDROID (21/11): ok | shallow | deep
// Ventilazione manuale (RCP in corso o apnea)
@property (nonatomic, readonly) BOOL ventilationManual;
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *breathTimes;   // istanti (clock) delle insufflazioni dell'ultimo minuto
@property (nonatomic, readonly) double respRateSet;                      // FR impostata
@property (nonatomic, readonly) NSInteger etco2Set;                      // EtCO2 impostata
// ANDROID (EtCO2 RCP 22/11): capnografia in RCP
@property (nonatomic, readonly, copy) NSArray<NSNumber *> *breathCo2;    // picco di CO2 di ciascuna insufflazione (parallelo a breathTimes)
@property (nonatomic, readonly) double co2CompressionAmp;                // ampiezza (mmHg) delle oscillazioni da compressione (0 = nessuna)
@property (nonatomic, readonly) double cprCompressionRate;               // compressioni/min per gli artefatti
@property (nonatomic, readonly) BOOL cprRateDisplay;                     // 05/12: indicatore RCP generico (layout senza feedback)
@property (nonatomic, readonly, copy) NSString *etco2CprMode;            // "auto" | "instructor" | nil
// ANDROID (RCP dettagliata 22/11)
@property (nonatomic, readonly, copy) NSString *cprRecoilQuality;        // ok | incomplete
@property (nonatomic, readonly, copy) NSString *cprHandsQuality;         // ok | wrong
@property (nonatomic, readonly) double cprFatigue;                       // 0..1
// ANDROID (ART RCP 22/11): pressione arteriosa cruenta in arresto
@property (nonatomic, readonly) double artCprBase, artCprBaseTarget, artCprBaseTau, artCprBaseAt, artCprAmp;
@property (nonatomic, readonly) BOOL artCprPaused;
// ANDROID (transizioni ritmo 22/11): preludio del cambio di ritmo in corso (nil = nessuno)
@property (nonatomic, readonly, strong) SLOnsetPlan *rhythmOnset;
@property (nonatomic, readonly) double rhythmOnsetStartAt;     // istante (clock) dell'inizio del preludio (fermo in pausa)
@property (nonatomic, readonly) double rhythmOnsetOffset;      // secondi trascorsi dall'inizio (tempo clinico)
// 05/12 (aritmie nuove): conduzione del flutter ("2:1", "3:1", "4:1", "variable"); effetto dell'adenosina in corso: FC dei QRS
// del piano (0 = nessuna: vale la FC impostata) e secondi dall'ultimo QRS (allarmi PAUSA/ASISTOLIA); stato per regia/controller
@property (nonatomic, readonly, copy) NSString *flutterConduction;
@property (nonatomic, readonly) NSInteger qrsRateOverride;
@property (nonatomic, readonly) double qrsPauseS;
@property (nonatomic, readonly, copy) NSDictionary *adenosine;
// ANDROID (ampiezza FV 22/11)
@property (nonatomic, readonly) double vfAmplitudeMv;
// ANDROID (12 derivazioni 22/11)
@property (nonatomic, readonly, strong) SLEcgMorph *ecgMorph;
@property (nonatomic, readonly) BOOL avBlockActive;
@property (nonatomic, readonly) NSInteger atrialRate;
@property (nonatomic, readonly) double vfFrequencyScale;
@property (nonatomic, readonly, copy) NSString *vfAmplitudeMode;   // auto | instructor
// ANDROID (numerici realistici 22/11): i numeri A SCHERMO (i layout mostrano questi)
@property (nonatomic, readonly) NSInteger monHeartRate, monPulseRate, monSpo2, monEtco2, monRespRate;
@property (nonatomic, readonly) NSInteger monArtSystolic, monArtDiastolic;   // -1 = non calcolato
@property (nonatomic, readonly) NSInteger monTemperatureTenths;
// transizioni attive: param -> {to, remaining_s}; catena: {active, name, step, steps, label, phase, remaining_s}
@property (nonatomic, readonly, copy) NSDictionary *transitions, *chain;
// ANDROID (funzioni 21/11)
@property (nonatomic, readonly, copy) NSDictionary *cprMetrics;         // {ccf_percent, arrest_s, cpr_s, ...}
@property (nonatomic, readonly, copy) NSDictionary *autoAction;         // {seq, text, until, remaining_s} oppure nil
@property (nonatomic, readonly, copy) NSArray<NSString *> *technicalAlarms;
@property (nonatomic, readonly) BOOL vehicleMotion;
@property (nonatomic, readonly) BOOL scenarioEnded;                     // end_scenario
@property (nonatomic, readonly) BOOL scenarioStarted;                   // start_scenario dato (NO = PRONTO)
@property (nonatomic, readonly) NSInteger patientMotionSet;             // movimento impostato (patientMotion include il mezzo)
// ANDROID (guasti 22/11)
@property (nonatomic, readonly, copy) NSArray<NSString *> *deviceFaults;
@property (nonatomic, readonly, copy) NSString *deviceReadiness;        // ready | attention | fault | dark
@property (nonatomic, readonly) BOOL deviceSelfTest;
@property (nonatomic, readonly) BOOL wallClockSynced;
@property (nonatomic, readonly) BOOL deviceFaultBeep;
@property (nonatomic, readonly) NSInteger faultBeepIntervalS;
@property (nonatomic, readonly) BOOL faultBeepDouble;
@property (nonatomic, readonly) NSInteger batteryShocksLeft;             // -1 = non simulata
// ANDROID (funzioni mancanti 22/11): linea arteriosa, PVC, T2, ventilazione, ritardi d'allarme, elettrodi
@property (nonatomic, readonly) NSInteger artDamping;                   // 0 ottimale, 1 sovrasmorzata, 2 sottosmorzata
@property (nonatomic, readonly) double artOffset;                       // mmHg aggiunti dal livello del trasduttore
@property (nonatomic, readonly) BOOL artOccluded, artZeroing, artNeedsZero;
@property (nonatomic, readonly) double artZeroingUntil, artFlushAt;
@property (nonatomic, readonly) int64_t artZeroedAtMs;                  // ora (epoch ms) dell'ultimo azzeramento (0 = mai)
@property (nonatomic, readonly) BOOL artZeroRequired;
@property (nonatomic, readonly) NSInteger artLevelCm;
@property (nonatomic, readonly) BOOL artFlushing;                       // prova di lavaggio negli ultimi 3 s
@property (nonatomic, readonly) BOOL cvpConnected;
@property (nonatomic, readonly) NSInteger cvp;                          // PVC media «vera» (mmHg)
@property (nonatomic, readonly, copy) NSString *cvpWave;                // normal | large_v | tamponade
@property (nonatomic, readonly) BOOL cvpNeedsZero, cvpLineOffAlarm;
@property (nonatomic, readonly) BOOL temp2Connected;
@property (nonatomic, readonly) NSInteger temperature2Tenths;
@property (nonatomic, readonly) NSInteger monCvp;                       // -1 = «---»
@property (nonatomic, readonly) NSInteger monTemperature2Tenths;
@property (nonatomic, readonly, copy) NSString *ventMode;               // spontaneous | ventilator | bag
@property (nonatomic, readonly) NSInteger ventRate, ventTidal;
@property (nonatomic, readonly) BOOL ventDisconnected;
@property (nonatomic, readonly) double ventStartAt;
@property (nonatomic, readonly) double ppv;
@property (nonatomic, readonly) BOOL ppvAuto;
@property (nonatomic, readonly) BOOL advancedAirway;
@property (nonatomic, readonly, copy) NSString *ecgElectrodeOff;        // ra | la | ll | v | nil
@property (nonatomic, readonly) NSInteger ecgNoise;
@property (nonatomic, readonly) BOOL limbReversal;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSNumber *> *alarmDelays;
@property (nonatomic, readonly, strong) SLAlarmGate *alarmGate;
@property (nonatomic, readonly) double alarmNow;                        // tempo clinico (per i ritardi)
@property (nonatomic, readonly) double clockNow;                        // clock dell'istantanea
@property (nonatomic, readonly) double apneaSeconds;
@property (nonatomic, readonly) BOOL techResolvable;
@property (nonatomic, readonly) BOOL spo2SignalPoorSet;
- (NSInteger)alarmDelay:(NSString *)k;
- (BOOL)fault:(NSString *)kind;              // il malfunzionamento è attivo e ha senso nel layout attivo
// parametri del ciclo NIBP fissati all'avvio
@property (nonatomic, readonly) double nibpTarget, nibpEnd;
@property (nonatomic, readonly) BOOL nibpCuffOK;

// derivati
@property (nonatomic, readonly) NSInteger pulseRate;             // PR periferica (FA rapida: deficit di polso)
@property (nonatomic, readonly) BOOL pulsePresent;        // dal ritmo
@property (nonatomic, readonly) BOOL ecgOrganized;        // ritmo con complessi QRS
@property (nonatomic, readonly) BOOL spo2Displayable;     // sonda + segnale + polso
@property (nonatomic, readonly) BOOL lowPerfusion;        // PAM bassa: SpO2 con "?"
@property (nonatomic, readonly) NSInteger displayedHeartRate; // FC da ECG, -1 = "---"
@property (nonatomic, readonly) NSInteger monDisplayedHeartRate; // FC a schermo (misurata dagli R-R)
@property (nonatomic, readonly, copy) NSString *vfAmplitudeClass; // nil se il ritmo non è FV
@property (nonatomic, readonly) NSInteger meanArterialPressure; // ultima NIBP, -1 se assente
@property (nonatomic, readonly) NSInteger artRawSystolic, artRawDiastolic;   // senza gli effetti della linea
@property (nonatomic, readonly) BOOL artNoNumbers;
@property (nonatomic, readonly) NSInteger artDisplayedSystolic;  // -1 = "--"
@property (nonatomic, readonly) NSInteger artDisplayedDiastolic;
@property (nonatomic, readonly) NSInteger artDisplayedMap;       // -1 = «---»
@property (nonatomic, readonly) NSInteger ppvShown;              // -1 = non mostrata

// Profilo del bracciale al tempo t: fase, pressione (mmHg), indice del gradino di sgonfiaggio.
- (SLNibpPhase)nibpPhaseAt:(NSTimeInterval)t pressure:(double *)pressure step:(NSInteger *)step;
@end

FOUNDATION_EXPORT double SLNibpTotalDuration(SLSnapshot *s);

@interface SimulationState : NSObject

@property (nonatomic, readonly, copy) NSString *deviceId;   // "monitor-01"

// Accensione del dispositivo simulato: condivisa tra tutti i layout, parte spenta
// e torna spenta con reset_scenario (la imposta la UI, non l'API).
// ANDROID (guasti 22/11): con la batteria simulata esaurita (battery_dead) il dispositivo non si accende.
@property (atomic) BOOL devicePowered;
// ANDROID (BugFixController 5): chi ha acceso il dispositivo — "partecipanti" o "istruttore"
@property (atomic, copy) NSString *powerBy;

// Versione dell'app mostrata in /api/v1/state (CFBundleShortVersionString). La imposta l'app all'avvio.
@property (class, atomic, copy) NSString *appVersion;

+ (NSArray<NSString *> *)supportedRhythms;
+ (NSArray<NSString *> *)supportedSensors;
+ (BOOL)rhythmHasPulse:(NSString *)rhythm;
+ (NSDictionary<NSString *, NSNumber *> *)defaultAlarmLimits;
+ (NSArray<NSNumber *> *)nibpIntervals;     // 0, 1, 2, 3, 5, 10, 15, 30, 60 minuti

- (instancetype)initWithDeviceId:(NSString *)deviceId;

+ (NSDictionary<NSString *, NSNumber *> *)defaultOximeterLimits;

+ (NSArray<NSNumber *> *)defibEnergies;
+ (NSArray<NSString *> *)supportedLayouts;
// [{id, name, category, kind}] per i menu dei layout (da SFLayoutCatalogAll: «Default» poi «Personalizzati»)
+ (NSArray<NSDictionary<NSString *, NSString *> *> *)layoutCatalog;


@property (atomic) NSTimeInterval muteDuration;      // default 20 s (mai 0 o NaN)

// Clock iniettabile per i test (di serie: systemUptime)
@property (atomic, copy) NSTimeInterval (^clock)(void);

// ---- ANDROID: superficie nuova ----
// Scenario: PRONTO → in corso ⇄ pausa → terminato → reset → PRONTO
- (BOOL)isScenarioStarted;
@property (atomic, readonly) NSInteger scenarioStartSeq;   // cresce a ogni avvio vero (il registro apre la sessione)
// Ora sincronizzata (ms epoch) per tutti gli orari scritti: registro, eventi, NIBP, fine scenario
- (int64_t)wallNowMs;
// Voci del registro prodotte dal cuore (SFSessionLog): eventi con seq > seq
- (NSArray<SLStateEvent *> *)stateEventsSince:(NSInteger)seq;
/** 05/12 CONTRATTO per altri pannelli (es. magnesio): termina la torsione di punta verso il ritmo `to` con il suo preludio
 *  («torsades_end»: ultimo complesso, breve pausa, ritmo nuovo; come set_rhythm con onset "auto"). NO se il ritmo non è la
 *  torsione o `to` non è un ritmo supportato. Thread-safe (lock dello stato, rientrante). */
- (BOOL)terminateTorsadesTo:(NSString *)to;
- (NSInteger)stateEventSeq;
// Trend dei parametri a schermo (IN-14): righe {t, ...} con t >= since, una ogni step s
- (NSArray<NSDictionary *> *)trendSince:(double)since step:(NSInteger)step;
- (double)trendIntervalS;
// Volume di sistema del tablet letto dalla UI (posta SLTabletVolumeNotification se cambia per comando)
- (void)reportTabletVolume:(NSInteger)percent;
@property (atomic, readonly) NSInteger tabletVolumePercent;  // -1 = ignoto
// RCP: cambio dell'operatore (azzera la fatica) e adrenalina registrata (modello EtCO2)
- (void)noteCprRescuerSwap;
- (void)noteEpinephrine;

@end

// Metodi del cuore implementati nei file di categoria (SimulationState+Commands/+State/+Defib.m): stessi selettori di prima
@interface SimulationState (Core)
- (SLSnapshot *)snapshot;

// Applica un comando API. Ritorna YES se applicato; altrimenti *error contiene
// un messaggio leggibile (in inglese tecnico, stabile per i client).
- (BOOL)applyCommand:(NSDictionary *)command error:(NSString **)error;
// Controlla il valore di un comando "transition" (parametri, ritmo, durata) SENZA applicarlo.
- (BOOL)validateTransition:(NSDictionary *)value error:(NSString **)error;

// Avvia un ciclo NIBP simulato (solo software). NO se già in corso.
- (BOOL)startNibpMeasurementError:(NSString **)error;

// Da chiamare periodicamente: completa la misura NIBP e fa scadere il silenziamento.
- (void)tickAtTime:(NSTimeInterval)now;

- (void)resetScenario;

// Il saturimetro (client HTTP) ha appena interrogato lo stato: "online" per qualche secondo
- (void)noteOximeterSeen;
// Defibrillatore: shock sincronizzato in attesa -> la UI segnala ogni onda R rilevata dall'ECG
- (void)defibRWaveAt:(NSTimeInterval)t;
// Rappresentazione JSON-serializzabile per /api/v1/state
- (NSDictionary *)stateDictionary;
// Ripresa dopo un crash: stato completo (formato kExportFormat) e ripristino (YES = ok)
- (NSDictionary *)exportState;
- (BOOL)restoreState:(NSDictionary *)state error:(NSString **)error;
@end

