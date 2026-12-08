// similFranz Controller — parti interne della regia (CtlViewController), divisa in tre file:
//   CtlViewController.m   costruzione, aggiornamento, tessere, sonde, barra di regia, collegamento, avvisi, verifica da Mac
//   CtlVCEditor.m         pannello centrale: parametri (cursori semplici), ritmi, insorgenza e ampiezza FV, morfologia ECG,
//                         terapia elettrica e regia DAE, malfunzionamenti, esito delle scariche, monitor e allarmi, Sala
//   CtlVCRegia.m          regia (Subito/Prepara, Applica, pausa, FINE SCENARIO), menu del monitor e dei layout, colonna
//                         sinistra (Stati, Scenario, Registro, Storia Sim), stati salvati, editor degli scenari
// 0.4.0 (04/12/2026): porting delle funzioni del controller Android (CtlViewController.kt), con i cursori semplici dell'iPad.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "CtlViewController.h"
#import "CtlModel.h"
#import "CtlUI.h"
#import "CtlSheet.h"
@class CtlDrugsPanel, CtlPairingView, CtlDebriefView, CtlSala, CtlCprPanel, CtlFxPanel, CtlEcgPanel, CtlSensorTile;

#define VCF(...) [NSString stringWithFormat:__VA_ARGS__]
#define VCLW 252.0
#define VCRW 264.0
#define VCCX (16 + VCLW)
#define VCCW (CTL_W - 32 - VCLW - VCRW)
#define VCRX (CTL_W - 8 - VCRW)
#define VCBARY 696.0
#define VCBARH 64.0
#define VCCOLB 688.0
#define VCDEVH 52.0
#define VCLEFTY 170.0         // schede sinistre a VCTOP (44) + 8
#define VCTOP 118.0           // 05/12: carte sotto la barra di stato (22) e le tessere (26…110)
#define VCSTATH 22.0          // barra di stato in cima, a tutta larghezza
#define VCTILEY 26.0
#define VCTILEH 84.0
#define VCLEFTH (VCCOLB - VCLEFTY)

extern const NSInteger kSubitoSec;                 // «Subito»: il valore arriva gradualmente in 20 s
extern NSString *const kNotStartedText;
NSArray<NSNumber *> *VCPrepDurations(void);
NSDictionary *VCPDef(NSString *key);
UIColor *VCPColor(NSString *key);
NSArray<NSString *> *VCRhythmOrder(void);
NSArray<NSString *> *VCTileOrder(void);
NSArray<NSString *> *VCTileParams(NSString *tile);
NSArray<NSDictionary *> *VCPresetStates(void);
NSString *VCDur(NSInteger s);
NSString *VCClock(NSInteger s);
NSString *VCNum(id v, NSInteger dec);
NSString *VCDesc(id v);
NSString *VCScenPhase(NSDictionary *st);
NSString *VCKindName(NSString *k);
BOOL VCIsArrest(id r);
NSString *CtlDescribeBlock(NSString *rhythm, NSDictionary *params, NSDictionary *extra);

// tessera di una sonda: attaccata (colore pieno) / staccata; armata = il prossimo tocco stacca
@interface CtlSensorTile : UIControl
- (instancetype)initWithFrame:(CGRect)frame key:(NSString *)key name:(NSString *)name icon:(NSString *)icon color:(UIColor *)color;
@property (nonatomic, readonly, copy) NSString *key;
@property (nonatomic, readonly) BOOL isOn;
- (void)setArmed:(BOOL)a;
- (void)show:(BOOL)on;
- (void)reserve:(CGFloat)w;
@end

@interface CtlViewController () {
@public
    CtlModel *_m;
    NSString *_updAsked; NSInteger _updPct;
    // tessere
    NSMutableDictionary<NSString *, UIControl *> *_tiles; NSMutableDictionary<NSString *, UILabel *> *_tileValue, *_tileSub, *_tileCap;
    NSMutableDictionary<NSString *, NSString *> *_tileCapText;
    NSMutableDictionary<NSString *, UIView *> *_tileLine; NSMutableDictionary<NSString *, CtlDashBox *> *_tileDash; NSMutableDictionary<NSString *, UILabel *> *_tileArrow;
    UILabel *_tileRhythm, *_tileEcg; BOOL _warnPhase;
    NSString *_sel;
    // sinistra
    CtlTabs *_leftSeg; UIScrollView *_leftScroll; UIView *_leftFooter; NSString *_leftSig; NSInteger _open;
    NSMutableArray<NSDictionary *> *_custom; NSString *_lastState; NSTimeInterval _endArmed;
    UILabel *_phaseClock; CGRect _openRect; BOOL _pauseInit; UIControl *_clockBtn;
    UILabel *_regLast; CtlButton *_regDeb; NSInteger _quickSession;
    BOOL _leftResetTop; NSString *_lastRunKey; double _rowsFrozenUntil;
    NSMutableArray *_updaters; NSMutableDictionary<NSString *, NSNumber *> *_setTouched;
    UIView *_outcome; NSString *_outcomeSig; NSInteger _outcomeShock; CtlSheet *_outcomeSheet; UILabel *_outcomeLeft; BOOL _occlSaid;
    NSMutableDictionary<NSString *, CtlButton *> *_siteBtn;
    NSMutableDictionary<NSString *, NSNumber *> *_quickCount; NSString *_quickFlash; NSTimeInterval _quickFlashUntil; CtlDebriefView *_debrief;
    // centro
    UIView *_center, *_edBody; UILabel *_edTitle, *_edSub, *_msg; NSString *_edBuilt;
    UIView *_msgBox; UILabel *_msgIcon; CtlDashBox *_msgDash; CtlButton *_infoBtn; NSString *_flashKind;
    NSMutableDictionary<NSString *, CtlParamRow *> *_rows; NSMutableDictionary<NSString *, CtlButton *> *_rhythmBtn;
    UILabel *_nibpInfo;
    NSMutableDictionary<NSString *, NSNumber *> *_sensorArmed;
    double _cancelArmed; NSDictionary *_discarded; NSString *_discardedRhythm; BOOL _hasDiscarded; double _discardedUntil;
    NSNumber *_lockShown;
    // insorgenza, ampiezza FV, morfologia ECG
    BOOL _onsetImmediate; NSArray *_lastRhy; id _vfPick;
    UILabel *_onsetCap; NSMutableArray<CtlButton *> *_onsetSeg;
    UIView *_onsetBand; UILabel *_onsetTitleL, *_onsetTextL; UIView *_onsetBar; CtlButton *_onsetSkipBtn;
    UIView *_vfRow; NSMutableDictionary<NSString *, CtlButton *> *_vfBtns; UILabel *_vfInfo1, *_vfInfo2, *_vfInfo3;
    double _onsetSkipAt, _vfTapAt; NSMutableDictionary<NSString *, NSNumber *> *_rhyTapAt;
    NSMutableDictionary<NSString *, NSNumber *> *_monChangedAt, *_monLastVal; id _rampStateObj; double _rampStateAt;
    id _pendingMorph, _discardedMorph;
    CtlEcgPanel *_ecgPanel; CtlButton *_ecgNavBtn, *_ecgNormBtn; UILabel *_ecgNowL;
    // flutter (conduzione) e adenosina (pannello «adeno»)
    UIView *_condRow; NSMutableDictionary<NSString *, CtlButton *> *_condBtns;
    double _condTapAt; NSString *_adCueSaid;
    NSMutableDictionary<NSString *, NSNumber *> *_ecgTapAt; NSNumber *_ecg12Seen;
    // destra
    NSMutableDictionary<NSString *, UISwitch *> *_sw; NSMutableDictionary<NSString *, NSNumber *> *_swTouched;
    NSMutableDictionary<NSString *, CtlSensorTile *> *_sensorTile;
    CtlButton *_powerBtn; double _powerArmed;
    CtlButton *_cprBtn, *_ventBtn, *_nibpBtn, *_muteBtn, *_touchBtn, *_layoutBtn, *_salaBtn;
    BOOL _muteShown;
    // dispositivi
    UILabel *_batt, *_monBatt, *_volText, *_sigText; UIView *_battBody, *_battFill, *_monBody, *_monFill; UIImageView *_battBolt, *_monBolt, *_volIcon;
    NSString *_volKey; NSArray<UIView *> *_sigBars; double _sigAt; NSInteger _sigShown; NSNumber *_sigForced;
    // regia
    UIView *_statDot;
    BOOL _errTick;      // un controllo programmato per far sparire l'errore dopo 8 s
    UIView *_daeVoice; UILabel *_daeVoiceNow, *_daeVoiceLog; NSMutableArray<NSArray *> *_daeVoiceHist; NSString *_daeVoiceLast;
    UILabel *_wallClock, *_statName; UIView *_statBar; NSArray<UIView *> *_statItems;
    UILabel *_clock, *_pendLabel, *_busyText, *_clockSub, *_modeLabel, *_durLabel, *_phaseLine;
    CtlButton *_pauseBtn, *_applyBtn, *_cancelBtn, *_monBtn, *_endBtn, *_takeBtn;
    NSArray<CtlButton *> *_modeBtns, *_durBtns; NSString *_choiceKey, *_phaseKey;
    UIView *_busyBar, *_bar; BOOL _wasMine;
    UIView *_linkBar, *_staleCover; UILabel *_linkText; CtlButton *_linkBtn;
    double _takeArmed, _lastRefreshAt;
    BOOL _scenBusy; double _stateBusyUntil, _scenBusyUntil;
    UIView *_noticeBox; UILabel *_noticeText; CtlButton *_noticeBtn;
    long long _autoSeqSeen, _autoUndone, _undoInFlight, _tx12Dismissed, _tx12Flashed; double _autoUntilLocal; NSString *_noticeKind;
    NSNumber *_daePending; double _layoutAskedAt; NSNumber *_daeMode; UILabel *_sensorHint; NSMutableDictionary<NSValue *, NSValue *> *_origFrame;
    UIView *_foldTail; BOOL _obsForce;
    UILabel *_roleTag; BOOL _observing; NSString *_obsWho; double _obsSaidAt, _obsBlockedAt;
    NSMutableDictionary<NSString *, NSNumber *> *_pending; NSString *_pendingRhythm; BOOL _prepare; NSInteger _prepSec;
    NSString *_flash; NSTimeInterval _flashUntil;
    BOOL _endReopenTried; double _loadedAt; NSInteger _lastShockSeen;
    CtlPairingView *_pairing;
    BOOL _forceRegia;
    CtlSala *_sala; CtlCprPanel *_cprPanel; double _cprTapAt; CtlFxPanel *_fxPanel;
    // malfunzionamenti, sequenza degli esiti
    BOOL _faultsOpen, _faultsMore; double _faultClearArmed; NSMutableDictionary<NSString *, NSNumber *> *_faultLocal;
    NSArray<NSString *> *_seqLocal;
    NSMutableDictionary<NSString *, NSArray *> *_trSeen;
    // farmaci (05/12): pannello centrale «drugs» (CtlDrugsPanel), aperto dalla tessera FARMACI
    CtlDrugsPanel *_drugsPanel;
    // tema (05/12): la regia si ricostruisce al cambio; quella vecchia si ritira
    NSTimer *_tickTimer, *_rampTimer; BOOL _retired, _noSplash;
}
@end

// CtlViewController.m
@interface CtlViewController (Main)
- (void)refresh;
- (void)flash:(NSString *)t;
- (void)flash:(NSString *)t sec:(double)sec;
- (void)flashInfo:(NSString *)t sec:(double)sec;
- (void)refreshMsg;
- (NSNumber *)valueFor:(NSString *)key;
- (NSNumber *)targetFor:(NSString *)key;
- (NSNumber *)monitorOn;
- (void)switchDaeMode:(BOOL)dae;
- (void)showSplash:(BOOL)staticOnly;
- (void)siteTapped:(CtlButton *)b;
- (void)sensorSet:(CtlSensorTile *)t on:(BOOL)on;
- (void)afterDelay:(double)s run:(void (^)(void))b;
@end

// CtlVCEditor.m
@interface CtlViewController (Editor)
- (void)buildEditor;
- (void)refreshEditor;
- (void)refreshRampNotes;
- (void)refreshOutcome;
- (void)placeOutcome;
- (void)rhythmTapped:(CtlButton *)b;
- (void)measureNibp:(CtlButton *)b;
- (void)openMonitorPanel;
- (void)openSala;
- (void)paintChoice:(CtlButton *)b on:(BOOL)on color:(UIColor *)c;
- (void)styleSala;
- (void)powerTapped;
- (void)stylePower:(CtlButton *)b;
- (void)rebuildKeepingScroll;
- (void)send:(CtlButton *)b name:(NSString *)name value:(id)value critical:(BOOL)critical ok:(NSString *)okText extra:(NSDictionary *)extra then:(void (^)(BOOL ok))then;
- (NSString *)onsetMode;
- (id)effMorph;
@end

// CtlVCRegia.m
@interface CtlViewController (Regia)
- (NSInteger)pendingCount;
- (NSString *)pendingSummary;
- (void)modeChanged:(BOOL)want;
- (void)guardPending:(NSString *)what go:(void (^)(void))go;
- (void)applyPending;
- (void)cancelPending;
- (void)cancelTapped;
- (void)togglePause;
- (void)clockMenu;
- (void)takeControl;
- (void)endTapped;
- (void)monitorMenu;
- (void)layoutMenu;
- (void)themeMenu;
- (NSString *)layoutName:(id)lid;
- (void)sensorTapped:(CtlSensorTile *)t;
- (void)ventilate;
- (void)cprTapped;
- (void)toggleMute;
- (void)touchPatient;
- (void)leftChanged;
- (void)refreshLeft;
- (void)logQuick:(NSString *)kind text:(NSString *)text tag:(NSString *)tag key:(NSString *)key;
- (void)openDebrief:(BOOL)all;
- (void)openArchived:(NSDictionary *)r;
- (void)openPdf:(NSString *)path;
- (NSDictionary *)currentBlock;
@end
