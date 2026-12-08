// similFranz Monitor — profili sonori e di comportamento degli allarmi per layout (Foundation pura, testabile su macOS).
// Ogni layout ha: le tre melodie d'allarme (alta / media / bassa-tecnica) come sequenze di impulsi sintetizzati, il timbro,
// il bip del QRS / polso (tono che segue la SpO2 o fisso), la durata della pausa audio, cosa fa un nuovo allarme durante
// la pausa, l'alternanza dei messaggi multipli e quali allarmi memorizzati (latched) continuano a suonare.
// Tutti i suoni sono SINTETIZZATI (nessuna registrazione dei produttori). Fonti e grado di certezza per dispositivo:
// INVENTARIO_porting/ALLARMI_REALISMO.md. I profili dei dispositivi in commercio esistono solo nell'edizione privata
// (#ifndef SF_PUBLIC): la pubblica ha solo i profili generici IEC 60601-1-8 (ICU, extraH, DAE).
#import <Foundation/Foundation.h>

#define SF_MAXPULSE 16

/** un impulso della melodia: inizio (s dall'inizio del ciclo), durata (s), frequenza fondamentale (Hz), ampiezza relativa
 *  (0 = 1) e frequenza d'arrivo per un glissando (0 = tono fisso) */
typedef struct { float t, d, f, amp, f2; } SFPulse;
/** melodia ripetuta: n impulsi, periodo di ripetizione (s); once = suona una sola volta (allarmi bassi senza ripetizione) */
typedef struct { int n; float period; int once; SFPulse p[SF_MAXPULSE]; } SFTonePattern;

typedef NS_ENUM(int, SFPauseBreak) {
    SFPauseBreakNone = 0,        // la pausa tiene fino alla fine («allarmi in pausa»: nessun allarme annunciato)
    SFPauseBreakLethal = 1,      // un NUOVO allarme letale (FV, TV, asistolia, apnea) interrompe la pausa (di serie)
    SFPauseBreakNewHigh = 2,     // qualsiasi NUOVO allarme di priorità alta interrompe la pausa
    SFPauseBreakNewAny = 3       // qualsiasi NUOVO allarme fisiologico (alto o medio) interrompe la pausa
};

typedef struct {
    char key[24];                // id del profilo (registro, test)
    SFTonePattern high, medium, low;
    float harm[6];               // timbro: ampiezze delle armoniche 1..6 della fondamentale
    float edge;                  // salita / discesa di ogni impulso (s)
    float gain;                  // volume relativo degli allarmi (1 = come prima)
    // bip del battito
    float qrsHz;                 // tono fisso del QRS quando la SpO2 non è misurabile (o il tono non la segue)
    float qrsSec;                // durata del bip
    float qrsHarm2, qrsHarm3;    // timbro del bip
    int   pitchFollowsSpO2;      // 1 = il tono del bip sale/scende con la SpO2
    float spo2Hz100;             // frequenza a SpO2 100 %
    float spo2SemisPerPoint;     // semitoni per punto di SpO2 (scende sotto 100)
    float spo2MinHz;             // limite inferiore del tono
    // comportamento
    int   monitorAlarms;         // 0 = DAE: nessun allarme fisiologico sonoro (solo voce e toni del DAE)
    float pauseSec;              // durata della pausa audio del tasto principale (s)
    SFPauseBreak pauseBreak;     // nuovo allarme durante la pausa
    float cycleSec;              // messaggi multipli della stessa priorità: alternanza ogni N s (0 = solo il primo)
    int   latchAudible;          // allarmi memorizzati che continuano a SUONARE: 0 = nessuno, 2 = medi e alti, 3 = solo alti
    int   highOnlyVfVt;          // 1 = melodia ALTA solo per FV/TV, gli altri allarmi alti suonano come i medi (alcuni monitor-defibrillatori)
    int   vfvtIgnoresPause;      // 1 = l'allarme FV/TV suona anche con gli allarmi silenziati (tranne carica e pacing)
} SFSoundProfile;

#ifdef __cplusplus
extern "C" {
#endif
/** profilo del layout (id del catalogo); i layout sconosciuti (personalizzati) usano il generico IEC */
SFSoundProfile SFSoundProfileForLayout(NSString *layout);
/** frequenza del bip del battito per il profilo (SpO2 misurabile o no) */
double SFProfileBeepHz(const SFSoundProfile *p, NSInteger spo2, BOOL spo2Valid);
/** campione (−1..1, senza il volume) della melodia d'allarme `level` (1 bassa, 2 media, 3 alta) al tempo t dall'inizio */
double SFProfileAlarmSample(const SFSoundProfile *p, int level, double t);
/** durata di un ciclo della melodia (s); 0 = nessuna melodia */
double SFProfileAlarmPeriod(const SFSoundProfile *p, int level);
/** messaggio da mostrare ora fra quelli della stessa priorità più alta (alternanza ogni cycleSec), con «  (+N)» se ce ne
 *  sono altri; levels: messaggio -> priorità (SLAlarmResult.levels) */
NSString *SFProfileCycledMessage(const SFSoundProfile *p, NSArray<NSString *> *messages, NSDictionary<NSString *, NSNumber *> *levels, double now);
/** descrizione leggibile del profilo (test e documento) */
NSString *SFSoundProfileDescribe(NSString *layout);
#ifdef __cplusplus
}
#endif
