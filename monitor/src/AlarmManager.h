// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/core-engine/src/main/kotlin/it/simulafranz/core/AlarmManager.kt (cuore Android) — back-port 04/12/2026
// SimulaFranz_Monitor — valutazione allarmi (Foundation pura, testabile su macOS).
// Usa i limiti configurabili (SLSnapshot.alarmLimits), i ritardi d'allarme (SLAlarmGate), i numeri «a schermo»
// (SFMonitorNumerics) e lo stato dei sensori.
#import <Foundation/Foundation.h>
@class SLSnapshot;

typedef NS_ENUM(NSInteger, SLAlarmLevel) {
    SLAlarmNone = 0,
    SLAlarmTechnical,   // sensore scollegato / segnale scarso (ciano, priorità bassa)
    SLAlarmMedium,      // giallo
    SLAlarmHigh         // rosso
};

@interface SLAlarmResult : NSObject
@property (nonatomic, readonly) SLAlarmLevel level;
@property (nonatomic, readonly, copy) NSArray<NSString *> *messages;   // ordinati per priorità
@property (nonatomic, readonly, copy) NSSet<NSString *> *violated;     // parametri in allarme: hr, spo2, rr, etco2, nibp, art, temp
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSNumber *> *severity;  // parametro -> SLAlarmLevel (medio/alto)
/** ANDROID (IN-05/IN-06): messaggio -> priorità (registro degli allarmi) */
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSNumber *> *levels;
- (instancetype)initWithLevel:(SLAlarmLevel)level messages:(NSArray<NSString *> *)messages violated:(NSSet<NSString *> *)violated
                     severity:(NSDictionary<NSString *, NSNumber *> *)severity levels:(NSDictionary<NSString *, NSNumber *> *)levels;
@end

#ifdef __cplusplus
extern "C" {
#endif
/** ANDROID (IN-11): monitor-defibrillatori che leggono l'ECG anche dalle piastre (derivazione PIASTRE): extraH e tutti i layout
 *  di tipo «defib» del catalogo (più il alcuni dispositivi nell'edizione privata). */
BOOL SLPadsEcgLayout(NSString *layout);
/** ANDROID (IN-04): allarmi di priorità ALTA «letali» che interrompono la pausa audio quando compaiono durante la pausa. */
NSSet<NSString *> *SLPauseBreakingAlarms(void);
#ifdef __cplusplus
}
#endif

/** ANDROID (IN-04): sorveglia la pausa audio. Gli allarmi letali già presenti quando si silenzia restano silenziati; uno
 *  NUOVO (o che ricompare dopo essere cessato) interrompe la pausa: update ritorna YES e chi chiama riattiva il suono
 *  (mute_alarms false). Comportamento della maggior parte dei monitor e dei monitor-defibrillatori (IEC 60601-1-8). */
@interface SLAlarmPauseGuard : NSObject
/** cosa interrompe la pausa (SFPauseBreak di SFAlarmProfiles.h): 0 niente, 1 nuovo letale (di serie), 2 nuovo alto,
 *  3 nuovo alto o medio. Cambiarlo durante una pausa non la interrompe (i messaggi presenti diventano «già noti»). */
@property (nonatomic) int breakMode;
- (BOOL)update:(BOOL)muted r:(SLAlarmResult *)r;
- (BOOL)update:(BOOL)muted result:(SLAlarmResult *)r;   // alias usato dalla UI (MonitorViewController, NSSelectorFromString)
@end

@interface AlarmManager : NSObject
+ (SLAlarmResult *)evaluate:(SLSnapshot *)snapshot;
@end
