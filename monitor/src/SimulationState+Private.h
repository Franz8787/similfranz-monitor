// Portato da core-state/.../SimulationStateSnapshot.kt (cuore Android) — back-port 04/12/2026
// Header PRIVATO del cuore: le proprietà dell'istantanea in scrittura («internal set» del Kotlin). Lo importano solo
// SimulationStateSnapshot.m e SimulationState*.m: la UI usa SimulationState.h (sola lettura).
#import "SimulationState.h"

@interface SLDefibInfo ()
@property (nonatomic, readwrite) SLDefibMode mode;
@property (nonatomic, readwrite) BOOL padsConnected, sync, syncPending, aedShockAdvised, lastShockSynced, paceDemand, paceRunning,
                                 pacePaused, paceLeadsOff, paceActive, paceCapture, paceMechanical, voiceEnabled;
@property (nonatomic, readwrite) NSInteger energy, chargedEnergy, aedRemaining, shockCount, lastShockEnergy, paceRate, paceOutput,
                                 paceSetRate, chargeRefusedSeq, aedEffectiveEnergy;
@property (nonatomic, readwrite) SLDefibCharge charge;
@property (nonatomic, readwrite) double chargeProgress;
@property (nonatomic, readwrite) NSTimeInterval syncPendingSince, lastShockAt, sessionStart;
@property (nonatomic, readwrite) SLAedPhase aedPhase;
@property (nonatomic, readwrite, copy) NSString *message, *voicePrompt;
@property (nonatomic, readwrite) NSUInteger promptSeq;
@property (nonatomic, readwrite) BOOL padsCable, padsApplied, padsPediatric, aedChildMode, aedAwaitingAnalyze, syncMarkers, paceFalseCapture;
@property (nonatomic, readwrite, copy) NSArray<NSDictionary *> *events;
@end

@interface SLSnapshot ()
@property (nonatomic, readwrite) NSUInteger revision;
@property (nonatomic, readwrite, copy) NSString *rhythm;
@property (nonatomic, readwrite) NSInteger heartRate, spo2, respRate, etco2, systolic, diastolic;
@property (nonatomic, readwrite) BOOL spo2SignalValid;
@property (nonatomic, readwrite) BOOL ecgConnected, spo2Connected, nibpConnected, etco2Connected, artConnected, tempConnected, padsConnected;
@property (nonatomic, readwrite) BOOL ecgLeadsOffAlarm, spo2ProbeOffAlarm, artLineOffAlarm, peaNarrow;
@property (nonatomic, readwrite) double perfusionFraction, perfusionIndex;
@property (nonatomic, readwrite) BOOL spo2WeakSignal;
@property (nonatomic, readwrite) BOOL oxiConnected, oxiCuffOccluded, oxiPower, oxiOnline;
@property (nonatomic, readwrite) NSTimeInterval oxiSensorSince;
@property (nonatomic, readwrite) NSInteger oxiVolume, oxiMutedRemaining;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSNumber *> *oxiLimits;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSString *> *sensorSites;
@property (nonatomic, readwrite) BOOL spo2SignalSetting, spo2CuffOccluded, artCuffOccluded;
@property (nonatomic, readwrite) NSInteger spo2DelaySec;
@property (nonatomic, readwrite) BOOL spo2Searching, spo2Acquiring, spo2LowPerfusionFlag;
@property (nonatomic, readwrite) NSInteger patientMotion, patientMotionRemaining;
@property (nonatomic, readwrite) BOOL operatorTouch;
@property (nonatomic, readwrite) NSInteger temperatureTenths, crtTenths, crtAssessSeq;
@property (nonatomic, readwrite) BOOL crtEnabled;
@property (nonatomic, readwrite, copy) NSString *layout;
@property (nonatomic, readwrite) BOOL devicePowered;
@property (nonatomic, readwrite, strong) SLDefibInfo *defib;
@property (nonatomic, readwrite) SLNibpStatus nibpStatus;
@property (nonatomic, readwrite, copy) NSString *nibpError;
@property (nonatomic, readwrite) NSInteger nibpLastSystolic, nibpLastDiastolic;
@property (nonatomic, readwrite) NSTimeInterval nibpStartedAt;
@property (nonatomic, readwrite) NSDate *nibpMeasuredAt;
@property (nonatomic, readwrite) BOOL alarmsMuted, qrsBeepEnabled, simulationRunning;
@property (nonatomic, readwrite) NSInteger alarmsMutedRemaining, tabletVolume, tabletVolumeSeq, volume;
@property (nonatomic, readwrite) NSTimeInterval scenarioTime;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSNumber *> *alarmLimits, *alarmEnabled;
@property (nonatomic, readwrite) NSInteger nibpIntervalMin;
@property (nonatomic, readwrite) NSTimeInterval nibpNextAt;
@property (nonatomic, readwrite) BOOL autoPhysiology, cprActive;
@property (nonatomic, readwrite, copy) NSString *cprRateQuality, *cprDepthQuality;
@property (nonatomic, readwrite) BOOL ventilationManual;
@property (nonatomic, readwrite, copy) NSArray<NSNumber *> *breathTimes, *breathCo2;
@property (nonatomic, readwrite) double respRateSet;
@property (nonatomic, readwrite) NSInteger etco2Set;
@property (nonatomic, readwrite) double co2CompressionAmp, cprCompressionRate;
@property (nonatomic, readwrite) BOOL cprRateDisplay;
@property (nonatomic, readwrite, copy) NSString *etco2CprMode, *cprRecoilQuality, *cprHandsQuality;
@property (nonatomic, readwrite) double cprFatigue;
@property (nonatomic, readwrite) double artCprBase, artCprBaseTarget, artCprBaseTau, artCprBaseAt, artCprAmp;
@property (nonatomic, readwrite) BOOL artCprPaused;
@property (nonatomic, readwrite, strong) SLOnsetPlan *rhythmOnset;
@property (nonatomic, readwrite) double rhythmOnsetStartAt, rhythmOnsetOffset, vfAmplitudeMv;
@property (nonatomic, readwrite, copy) NSString *flutterConduction;   // 05/12 aritmie nuove
@property (nonatomic, readwrite) NSInteger qrsRateOverride;
@property (nonatomic, readwrite) double qrsPauseS;
@property (nonatomic, readwrite, copy) NSDictionary *adenosine;
@property (nonatomic, readwrite, strong) SLEcgMorph *ecgMorph;
@property (nonatomic, readwrite) BOOL avBlockActive;
@property (nonatomic, readwrite) NSInteger atrialRate;
@property (nonatomic, readwrite) double vfFrequencyScale;
@property (nonatomic, readwrite, copy) NSString *vfAmplitudeMode;
@property (nonatomic, readwrite) NSInteger monHeartRate, monPulseRate, monSpo2, monEtco2, monRespRate, monArtSystolic, monArtDiastolic, monTemperatureTenths;
@property (nonatomic, readwrite, copy) NSDictionary *transitions, *chain, *cprMetrics, *autoAction;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *technicalAlarms, *deviceFaults;
@property (nonatomic, readwrite) BOOL vehicleMotion, scenarioEnded, scenarioStarted;
@property (nonatomic, readwrite) NSInteger patientMotionSet;
@property (nonatomic, readwrite, copy) NSString *deviceReadiness;
@property (nonatomic, readwrite) BOOL deviceSelfTest, wallClockSynced, deviceFaultBeep, faultBeepDouble;
@property (nonatomic, readwrite) NSInteger faultBeepIntervalS, batteryShocksLeft;
@property (nonatomic, readwrite) NSInteger artDamping;
@property (nonatomic, readwrite) double artOffset;
@property (nonatomic, readwrite) BOOL artOccluded, artZeroing, artNeedsZero;
@property (nonatomic, readwrite) double artZeroingUntil, artFlushAt;
@property (nonatomic, readwrite) int64_t artZeroedAtMs;
@property (nonatomic, readwrite) BOOL artZeroRequired;
@property (nonatomic, readwrite) NSInteger artLevelCm;
@property (nonatomic, readwrite) BOOL cvpConnected;
@property (nonatomic, readwrite) NSInteger cvp;
@property (nonatomic, readwrite, copy) NSString *cvpWave;
@property (nonatomic, readwrite) BOOL cvpNeedsZero, cvpLineOffAlarm, temp2Connected;
@property (nonatomic, readwrite) NSInteger temperature2Tenths, monCvp, monTemperature2Tenths;
@property (nonatomic, readwrite, copy) NSString *ventMode;
@property (nonatomic, readwrite) NSInteger ventRate, ventTidal;
@property (nonatomic, readwrite) BOOL ventDisconnected;
@property (nonatomic, readwrite) double ventStartAt, ppv;
@property (nonatomic, readwrite) BOOL ppvAuto, advancedAirway;
@property (nonatomic, readwrite, copy) NSString *ecgElectrodeOff;
@property (nonatomic, readwrite) NSInteger ecgNoise;
@property (nonatomic, readwrite) BOOL limbReversal;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSNumber *> *alarmDelays;
@property (nonatomic, readwrite, strong) SLAlarmGate *alarmGate;
@property (nonatomic, readwrite) double alarmNow, clockNow, apneaSeconds;
@property (nonatomic, readwrite) BOOL techResolvable, spo2SignalPoorSet;
@property (nonatomic, readwrite) double nibpTarget, nibpEnd;
@property (nonatomic, readwrite) BOOL nibpCuffOK;
@end

// ---------------------------------------------------------------------------------------------------------------------
// Parte privata di SimulationState condivisa dai file SimulationState.m, SimulationState+Defib.m,
// SimulationState+Commands.m, SimulationState+State.m (divisione per dimensione: il Kotlin è un solo file di 4000 righe).
// Nomi delle ivar = nomi dei campi Kotlin. Tutto va chiamato con @synchronized(self) già acquisito (come il Kotlin).
#import "SFRandom.h"
@class SFMonitorNumerics, SFTrendStore;

// Errore di validazione di un comando: il Kotlin lo lancia (SLCmdError) e applyCommand / validateTransition lo trasformano
// nel messaggio di ritorno. Qui è una NSException col nome kSLCmdErrorName (catturata da applyCommand:error:).
// NB: senza -fobjc-arc-exceptions ARC può perdere qualche oggetto temporaneo a ogni comando rifiutato (pochi byte).
extern NSString *const kSLCmdErrorName;
FOUNDATION_EXPORT void SLFail(NSString *msg) __attribute__((noreturn));
FOUNDATION_EXPORT BOOL SLIsBool(id v);
FOUNDATION_EXPORT BOOL SLIsTrue(id v);                  // Kotlin: v == true
FOUNDATION_EXPORT NSNumber *SLNum(id v);                // Kotlin: v as? Number (un booleano NON è un numero)
FOUNDATION_EXPORT BOOL SLEq(id v, NSString *s);         // Kotlin: v == "stringa"
FOUNDATION_EXPORT NSInteger SLIntValue(id v, NSInteger min, NSInteger max, NSString *name);
FOUNDATION_EXPORT BOOL SLBoolValue(id v, NSString *name);
FOUNDATION_EXPORT NSString *SLRhythmName(NSString *r);
FOUNDATION_EXPORT NSString *SLNibpStatusName(SLNibpStatus s);
FOUNDATION_EXPORT NSDictionary *SLDefibDefaultConfig(void);
FOUNDATION_EXPORT NSInteger SLAedDefaultEnergy(NSString *layout);
FOUNDATION_EXPORT NSInteger SLManualDefaultEnergyFor(NSString *layout);
FOUNDATION_EXPORT NSInteger SLMaxEnergy(NSString *layout);
FOUNDATION_EXPORT void SLPacerRateRange(NSString *layout, NSInteger *lo, NSInteger *hi);
FOUNDATION_EXPORT NSInteger SLPacerMaxMa(NSString *layout);
FOUNDATION_EXPORT NSDictionary<NSString *, NSArray<NSNumber *> *> *SLParamRanges(void);
FOUNDATION_EXPORT NSDictionary<NSString *, NSArray<NSNumber *> *> *SLOxiLimitRanges(void);
FOUNDATION_EXPORT NSDictionary<NSString *, NSArray<NSNumber *> *> *SLLimitRanges(void);
FOUNDATION_EXPORT NSString *SLFormatHMS(int64_t ms);    // logTimeFormat (HH:mm:ss) di un istante epoch ms
static const NSInteger SLManualDefaultEnergy = 150;
static const double kAutoActionWindow = 5.0;            // finestra per annullare un avanzamento automatico (s)
static const NSInteger kExportFormat = 1;               // versione del formato di exportState
static const double kWallClockMin = 946684800000.0;     // set_wall_clock: 1/1/2000 – 1/1/2100 (ms epoch)
static const double kWallClockMax = 4102444800000.0;
static const double kDecisionTimeoutS = 10.0;
static const double kAedStopGraceS = 6.0;
static const double kPadsRepeatS = 15.0;
static const double kCprFatigueFullS = 120.0;

// rampa lineare di un parametro: {from,to,start,dur}
@interface SLRamp : NSObject
@property (nonatomic, readonly) NSInteger from, to;
@property (nonatomic, readonly) double start, dur;
+ (instancetype)from:(NSInteger)from to:(NSInteger)to start:(double)start dur:(double)dur;
@end
// rampa programmata nel futuro: {at,key,to,dur}
@interface SLScheduled : NSObject
@property (nonatomic, readonly) double at;
@property (nonatomic, readonly, copy) NSString *key;
@property (nonatomic, readonly) NSInteger to;
@property (nonatomic, readonly) double dur;
+ (instancetype)at:(double)at key:(NSString *)key to:(NSInteger)to dur:(double)dur;
@end
// risultato di pacingActive: attivo, cattura elettrica, cattura meccanica, falsa cattura
typedef struct { BOOL active, capture, mechanical, falseCapture; } SLPacing;

@interface SimulationState () {
@package
    BOOL powerBlocked;
    NSUInteger revision;
    NSString *rhythm;
    NSInteger hr, spo2, rr, etco2, sys, dia, volume;
    BOOL spo2Valid, muted, running, qrsBeep;
    double scenAccum, scenSince, pausedAt;
    BOOL scenEnded, scenStarted;
    BOOL ecgOn, spo2On, nibpOn, etco2On, artOn;
    NSMutableDictionary<NSString *, NSString *> *sites;
    double mutedUntil;
    SLNibpStatus nibpStatus; NSString *nibpError; double nibpStartedAt, nibpTarget, nibpEnd; BOOL nibpCuffOK;
    NSInteger nibpLastSys, nibpLastDia; NSDate *nibpMeasuredAt;
    NSMutableDictionary<NSString *, NSNumber *> *limits;
    NSMutableDictionary<NSString *, SLRamp *> *ramps;
    BOOL autoPhysio;
    NSDictionary<NSString *, NSNumber *> *baseline;
    NSArray *chainSteps; NSString *chainName; NSInteger chainIndex; double chainPhaseStart; BOOL chainActive, chainWaiting;
    double rampStartOverride;
    SLOnsetPlan *onset; double onsetStart; NSInteger onsetActIdx, onsetPhaseIdx;
    NSDictionary *onsetDeferred; NSDictionary<NSString *, NSNumber *> *onsetPre; BOOL onsetBaselineSet; NSInteger onsetSeq;
    NSDictionary *onsetLast;
    // 05/12 aritmie nuove: conduzione del flutter; adenosina (somministrata alle adenoGiven, effetto alle adenoAt; 0 = nessuna)
    NSString *flutterCond; double adenoGiven, adenoAt, adenoEnd; NSInteger adenoDose; NSString *adenoOutcome, *adenoResolved, *adenoText, *adenoRhythm;
    double vfAmp, vfFreq, vfManual, vfLastAt, vfShownAmp, vfShownFreq; NSNumber *pendingVfAmp;
    SLEcgMorph *ecgMorph; NSInteger atrialHr; NSDictionary *ecg12Last; NSInteger ecg12Count;
    SFMonitorNumerics *mon;
    NSMutableDictionary<NSString *, NSNumber *> *alarmOn;
    NSInteger nibpInterval; double nibpNext;
    BOOL cpr; NSInteger dEvSeq;
    NSMutableArray<NSNumber *> *breaths;
    NSMutableArray<SLScheduled *> *scheduled;
    double apneaSince; NSInteger spo2PreApnea;
    BOOL tempOn, padsOn, spo2LowPerf;
    BOOL oxiOn, oxiPower; double oxiConnAt, oxiMutedUntil, oxiSeenAt; NSInteger oxiVolume;
    NSMutableDictionary<NSString *, NSNumber *> *oxiLimits;
    NSInteger motion; double motionUntil, aedMotionSaidAt, touchUntil; BOOL nibpMotionHit;
    NSInteger spo2Delay, spo2Stage; double spo2ConnAt;
    NSInteger tempT, crtT; BOOL crtOn; NSString *layout; NSInteger crtSeq;
    SLDefibMode dMode; NSInteger dEnergy, dChargedEnergy; SLDefibCharge dCharge;
    double dChargeStart, dChargeDur, dReadyAt; BOOL dSync, dSyncPending; double dSyncSince;
    SLAedPhase aedPhase; double aedPhaseStart; BOOL aedAdvised, aedMotion;
    BOOL padsPoor; double padsPoorSaidAt;
    NSInteger cprRateQ, cprDepthQ; double cprFbAt; BOOL cprFbBad;
    double co2Flow, co2Auto; BOOL co2Manual; NSString *co2Display; BOOL co2CprSeen; double co2AutoNext; BOOL co2AutoSecond;
    double co2RunSince, co2LastAt, cprWork, epiAt;
    NSMutableArray<NSNumber *> *breathVals;
    double artBase; NSInteger cprRecoilQ, cprHandsQ, cprRateCpm; BOOL cprRateShow;   // 05/12: indicatore RCP generico
    NSString *dNote; double dNoteAt; NSString *dVoice; NSInteger dPromptSeq;
    NSInteger tabletVolume, tabletVolumeSeq, dChargeRefused;
    NSInteger dShocks, dLastEnergy; double dLastShock, dSession; BOOL dLastSync;
    NSInteger pRate, pOut; BOOL pDemand, pRun, pPaused;
    NSMutableArray<NSDictionary *> *dEvents;
    NSString *dEpisode; NSInteger dEff, cvEff;
    BOOL dDecision; NSString *dDecisionFrom; NSInteger dDecisionShock, dDecisionEnergy; BOOL dDecisionSync; double dDecisionAt;
    double noShockAt; NSString *laterSay; double laterSayAt;
    id cmdOutcomeShock;
    NSMutableDictionary<NSString *, id> *dCfg;
    BOOL padsCable, padsPed, aedChild;
    BOOL aedAwait; double aedAwaitSaidAt, aedMotionSince; BOOL aedMotionOverride; double aedGraceUntil;
    NSInteger seqIdx;
    BOOL vehicle; NSMutableOrderedSet<NSString *> *techAlarms; NSMutableOrderedSet<NSString *> *everOn;
    NSInteger artDampK, artLevel; BOOL artOcclK, artZeroReq, artZeroed, cvpZeroed; double artZeroUntil; int64_t artZeroedMs; double artFlushC;
    BOOL cvpOn; NSInteger cvpV; NSString *cvpWaveK; BOOL temp2On; NSInteger temp2T;
    NSString *ventModeK; NSInteger ventRateV, ventTidalV; BOOL ventDisc; double ventStart, ventNext; NSInteger ventPreArrest; BOOL airwayAdv;
    NSInteger ventArrestRate; double ppvSet;
    NSString *ecgElOff; NSInteger ecgNoiseK; BOOL limbRev;
    NSMutableDictionary<NSString *, NSNumber *> *alarmDelays;
    SLAlarmGate *alarmGate; double lastRespAt; SFTrendStore *trend;
    BOOL techResolv; NSMutableDictionary<NSString *, NSNumber *> *techSince;
    NSMutableDictionary<NSString *, NSNumber *> *labs;   // ordine: SLLabFieldKeys()
    NSMutableArray<SLStateEvent *> *stEvents; NSInteger stEvSeq;
    double aedNoCprSaidAt; BOOL padsMarginal;
    NSNumber *hemoPulse; double spo2AcqLen; NSDictionary<NSString *, NSNumber *> *capPre, *capTarget;
    double apCo2, apCo2At, apVentAt, co2Excess; BOOL peaNarrow;
    double mapS, mapSAt, mapLowSince; BOOL spo2Weak; NSInteger perfStep;
    NSMutableOrderedSet<NSString *> *faults; BOOL faultBeepOn; NSInteger battShocks; double battOnS, battLastAt; BOOL battReplacedSay;
    double faultSelfTestUntil, faultSaidAt;
    double cmLastAt, cmArrest, cmCpr, cprStoppedAt; NSMutableArray<NSMutableDictionary *> *cmShocks; NSMutableDictionary *cmPending; double cmShockAt;
    NSString *autoText; double autoUntil; NSInteger autoSeq; NSDictionary *autoUndo, *autoUndoDecision;
    int64_t wallOffsetMs; BOOL wallSynced;
    SFRandom random;
    double cprWorkAt; NSString *zeroBy; int64_t trendNibpAt;
    NSInteger scenStartSeq;
}
@end

// Metodi privati condivisi tra i file di categoria (SimulationState.m, +Defib, +Commands, +State)
@interface SimulationState (Internal)
- (instancetype)init;
- (instancetype)initWithDeviceId:(NSString *)deviceId;
- (BOOL)devicePowered;
- (void)setDevicePowered:(BOOL)v;
- (NSString *)powerBy;
- (void)setPowerBy:(NSString *)powerBy;
- (NSTimeInterval)muteDuration;
- (void)setMuteDuration:(NSTimeInterval)v;
- (BOOL)isScenarioStarted;
- (NSInteger)tabletVolumePercent;
- (int64_t)wallNowMs;
- (void)resetValues;
- (double)simNow;
- (double)pauseLag;
- (void)shiftClinicalTimes:(double)d;
- (NSInteger)param:(NSString *)k;
- (void)setParam:(NSString *)k value:(NSInteger)v;
- (void)rampParam:(NSString *)k to:(NSInteger)to duration:(double)dur;
- (void)applyRhythm:(NSString *)r;
- (void)hemoTransition:(BOOL)wasPulse now:(BOOL)nowPulse;
- (void)removeScheduled:(NSString *)key;
- (void)coupleEtCO2FromRR:(NSInteger)oldRR to:(NSInteger)newRR duration:(double)duration;
- (BOOL)co2ModelOn;
- (double)cprFatigueFrac;
- (NSInteger)dQ;
- (NSInteger)rQ;
- (double)epiShape:(double)now;
- (NSInteger)ventPerMin:(double)now;
- (double)rateFactorLo:(double)lo hi:(double)hi min:(double)min;
- (double)artCprPeak:(double)now;
- (double)artCprRelax:(double)now;
- (double)artBaseTarget:(double)now;
- (double)artBaseTau;
- (double)co2AutoTarget:(double)now;
- (double)co2Level:(double)now;
- (double)co2ManualTarget:(double)now;
- (void)fatigueAdvance:(double)now;
- (void)co2Advance:(double)now;
- (void)co2AutoBreaths:(double)now autoRate:(NSInteger)autoRate;
- (void)reportTabletVolume:(NSInteger)percent;
- (void)noteCprRescuerSwap;
- (void)noteEpinephrine;
- (void)apneaPhysiologyAt:(double)now;
- (void)insufflate:(double)now;
- (BOOL)ventAuto;
- (double)ppvNow;
- (void)stEvent:(NSString *)kind text:(NSString *)text tag:(NSString *)tag;
- (void)stEvent:(NSString *)kind text:(NSString *)text tag:(NSString *)tag by:(NSString *)by extra:(NSDictionary *)extra;
- (NSArray<SLStateEvent *> *)stateEventsSince:(NSInteger)seq;
- (NSInteger)stateEventSeq;
- (NSArray<NSDictionary *> *)trendSince:(double)since step:(NSInteger)step;
- (double)trendIntervalS;
- (double)ventMinuteAlv:(NSInteger)rate tidal:(NSInteger)tidal;
- (void)ventCoupleEtco2:(double)oldVA new:(double)newVA;
- (void)setCvpWave:(id)v;
- (NSString *)techName:(NSString *)kind;
- (void)trendSample;
- (void)tickFunzioni:(double)now;
- (void)asystoleIfZeroRate;
- (BOOL)onsetModeOf:(id)v what:(NSString *)what;
- (BOOL)startOnset:(NSString *)to deferred:(NSDictionary *)deferred;
- (void)cancelOnset;
- (void)onsetAdvance:(double)now;
- (void)finishOnset:(SLOnsetPlan *)p;
- (void)setRhythmCommand:(NSString *)to auto:(BOOL)autoOnset;
// 05/12 aritmie nuove (SimulationState+Aritmie.m)
- (NSInteger)flutterRatioNow;
- (void)adenosineCommand:(id)value;
- (void)adenosineTick:(double)now;
- (void)adenosineReset;
- (NSInteger)adenosineQrsRate:(double)now pause:(double *)pauseS;
- (NSDictionary *)adenosineState:(double)now;
- (void)vfAdvance:(double)now;
- (double)vfAmpNow:(double)now;
- (double)vfFreqNow:(double)now;
- (void)vfPublish:(double)now;
- (BOOL)vfDetectable;
- (double)parseVfAmplitude:(id)v;
- (NSInteger)escapeRate;
- (NSInteger)atrialRateNow;
- (BOOL)avBlockActive;
- (void)applyEcgMorph:(SLEcgMorph *)m log:(BOOL)log;
- (void)transition:(id)value apply:(BOOL)apply;
- (void)transition:(id)value apply:(BOOL)apply onsetOk:(BOOL)onsetOk;
- (void)advanceRampsAt:(double)now;
- (void)advanceChainAt:(double)now;
- (NSInteger)cfg:(NSString *)k;
- (BOOL)cfgBool:(NSString *)k;
- (void)defibLog:(NSString *)text instructor:(BOOL)instructor;
- (void)defibNote:(NSString *)note;
- (void)aedSay:(NSString *)text;
- (void)aedPhase:(SLAedPhase)ph say:(NSString *)say;
- (SLLayoutTiming *)timing;
- (BOOL)realism;
- (BOOL)padsLive;
- (BOOL)ecgEff;
- (BOOL)pedEff;
- (NSInteger)aedEnergyEff;
- (NSString *)padsMissingVoice;
- (void)aedStartAnalysis:(NSString *)say;
- (void)aedStartAnalysis:(NSString *)say prefix:(NSString *)prefix;
- (BOOL)fx:(NSString *)kind;
- (BOOL)svcFault;
- (BOOL)padsDamaged;
- (BOOL)dedicatedAed;
- (NSString *)fVoice:(NSString *)key;
- (NSString *)fScreen:(NSString *)key;
- (void)updatePowerBlock;
- (BOOL)deviceOn;
- (BOOL)battNoCharge;
- (NSArray<NSString *> *)faultList;
- (NSString *)readiness;
- (NSInteger)faultBeepNowDouble:(BOOL *)dbl;
- (NSString *)faultPowerOnVoice;
- (NSString *)faultPowerOnNote;
- (void)faultShutdown:(NSString *)why;
- (void)padsContactSet:(BOOL)poor;
- (void)setDeviceFault:(NSString *)kind on:(BOOL)on;
- (BOOL)faultTickAt:(double)now;
- (void)defibDisarm:(NSString *)why;
- (void)defibDisarm:(NSString *)why aedRecover:(BOOL)aedRecover;
- (BOOL)aedShockable;
- (BOOL)aedCancelIfRhythmChanged;
- (void)defibStartChargeEnergy:(NSInteger)j;
- (BOOL)altPacingRuleA;
- (NSInteger)paceEffRate;
- (BOOL)demandFallbackRule;
- (BOOL)paceDemandEff;
- (SLPacing)pacingActive;
- (void)spo2Search:(double)sec;
- (NSDictionary<NSString *, NSNumber *> *)cfgParams:(NSString *)k;
- (NSDictionary<NSString *, NSNumber *> *)roscParamsCfg;
- (void)hemoCheck;
- (BOOL)apneaCo2On;
- (double)apneaCo2Now:(double)now;
- (double)mapNow;
- (void)perfAdvance:(double)now;
- (double)perfFraction:(double)map;
- (BOOL)effectivePulse;
- (void)defibConvertTo:(id)r;
- (void)defibDeliverSynced:(BOOL)synced;
- (void)startScenario;
- (double)scenTimeNow;
- (void)cprAccrue;
- (void)cprMetricsShock:(NSInteger)j synced:(BOOL)synced;
- (void)cprMetricsFinish:(NSMutableDictionary *)rec post:(NSNumber *)post;
- (void)cprMetricsCheck;
- (NSDictionary *)cprMetricsMap;
- (void)autoActionSet:(NSString *)text undo:(NSDictionary *)undo decision:(NSDictionary *)decision;
- (BOOL)autoActionActive;
- (BOOL)defibEcgAvailable;
- (BOOL)altPacingRuleB;
- (void)defibSetMode:(SLDefibMode)m;
- (void)defibPadsChanged;
- (void)defibPadsChanged:(BOOL)cable;
- (NSArray<NSString *> *)cprFeedback;
- (void)defibTickAt:(double)now;
- (BOOL)d3LeadsOffCheck;
- (void)defibRWaveAt:(NSTimeInterval)t;
- (NSString *)defibMessageAt:(double)now;
- (SLDefibInfo *)defibInfoAt:(double)now;
- (BOOL)defibCommand:(NSString *)name value:(id)value;
- (NSDictionary *)defibDictionary:(SLDefibInfo *)d;
- (NSDictionary *)exportPatient:(double)now;
- (void)restorePatient:(NSDictionary *)m now:(double)now;
- (void)spo2Connect:(BOOL)on;
- (void)setSensor:(NSString *)sensor connected:(BOOL)connected;
- (BOOL)validateTransition:(NSDictionary *)value error:(NSString **)error;
- (BOOL)applyCommand:(NSDictionary *)command error:(NSString **)error;
- (NSDictionary *)exportState;
- (BOOL)restoreState:(NSDictionary *)state error:(NSString **)error;
- (void)noteOximeterSeen;
- (void)resetScenario;
- (SLSnapshot *)snapshot;
- (BOOL)startNibpMeasurementError:(NSString **)error;
- (void)tickAtTime:(NSTimeInterval)now;
- (void)pausedTickAt:(double)now;
- (NSDictionary *)stateDictionary;
- (void)bumpScenarioStartSeq;
@end

static inline NSInteger rateCategory(NSInteger cpm) { return cpm < 100 ? 1 : cpm > 120 ? 2 : 0; }
