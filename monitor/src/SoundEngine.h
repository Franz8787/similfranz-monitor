// SimulaFranz_Monitor — sintetizzatore audio in tempo reale (AudioQueue, iOS 2+).
// Tutti i suoni sono generati dal codice (nessun file audio, nessun copyright):
//  - bip QRS/polso con tono legato alla SpO2 (acuto = alta, grave = bassa)
//  - allarmi a priorità alta / media / bassa con cadenze distinte
//  - NIBP: motore della pompa durante il gonfiaggio, "tss" della valvola a ogni
//    gradino di sgonfiaggio, sfiato finale.
#import <Foundation/Foundation.h>
#import "SFAlarmProfiles.h"

typedef NS_ENUM(NSInteger, SFAlarmSound) {
    SFAlarmSoundNone = 0,
    SFAlarmSoundLow,
    SFAlarmSoundMedium,
    SFAlarmSoundHigh
};

@interface SoundEngine : NSObject

@property (nonatomic, readonly) BOOL running;
@property (nonatomic, readonly, copy) NSString *lastError;   // diagnostica

- (BOOL)start;      // configura AVAudioSession + AudioQueue
- (void)stop;
- (void)idleTick:(double)now;   // AUDIT BATTERIA (05/12): coda in pausa dopo qualche secondo di silenzio (main thread)
// iPAD (05/12, «si disattiva l'audio»): UNA sola configurazione della sessione audio per tutta l'app.
// mic = NO → Playback; mic = YES (Sala con il microfono) → PlayAndRecord + DefaultToSpeaker + MixWithOthers, uscita forzata
// sull'altoparlante. Mai setActive:NO. Dopo ogni cambio (e dopo interruzioni / cambi di percorso) l'AudioQueue dei suoni
// del monitor viene riavviata, così i suoni escono sempre dall'altoparlante. Chiamabile da qualsiasi thread.
+ (void)setRecordingMode:(BOOL)mic;

@property (nonatomic) double volume;                  // 0..1 (master)

// Volumi per canale (0..1, relativi al volume generale), salvati e ripristinati alla riapertura dell'app
typedef NS_ENUM(NSInteger, SFVolChannel) { SFVolBeepECG = 0, SFVolBeepSpO2, SFVolAlarm, SFVolMonitor, SFVolVoice, SFVolCount };
- (double)gainFor:(SFVolChannel)c;
- (void)setGain:(double)g forChannel:(SFVolChannel)c;
+ (NSString *)nameForChannel:(SFVolChannel)c;

// Bip del battito: frequenza in Hz (fromECG: sorgente QRS -> volume "Bip ECG", altrimenti "Bip SpO2")
- (void)beepWithFrequency:(double)hz;
- (void)beepWithFrequency:(double)hz fromECG:(BOOL)ecg;
// Frequenza del bip in funzione della SpO2 (stile monitor reali)
+ (double)beepFrequencyForSpO2:(NSInteger)spo2;

- (void)setAlarm:(SFAlarmSound)alarm;

// Profilo sonoro del layout (SFAlarmProfiles): melodie d'allarme e bip del battito come il dispositivo. Idempotente:
// MonitorViewController lo chiama a ogni giro con il layout attivo.
- (void)setLayoutProfile:(NSString *)layout;
- (NSString *)profileKey;
- (SFSoundProfile)profile;
// Bip del battito con il tono del profilo: segue la SpO2 se misurabile (e se il dispositivo lo fa), altrimenti fisso
- (void)beatBeepFromECG:(BOOL)ecg spo2:(NSInteger)spo2 valid:(BOOL)valid;

// Pompa NIBP: in funzione mentre il bracciale si gonfia; pressione per il timbro
- (void)setPumpRunning:(BOOL)running pressure:(double)mmHg;
- (void)valveStep;          // breve sfiato a ogni gradino
- (void)valveDump;          // sfiato finale lungo

// Defibrillatore: 0 = silenzio, 1 = carica (tono che sale con progress 0..1), 2 = carico/pronto (bip continui)
- (void)setDefibTone:(NSInteger)mode progress:(double)progress;
- (void)shockSound;         // scarica: «cia-clack» dei relè + tonfo (ANDROID 25/11). Lo suona MonitorViewController a ogni
                            // scarica erogata (shockCount che cresce), su qualsiasi layout: i layout NON lo chiamano più.
- (void)metronomeTick;      // metronomo RCP del DAE
// ANDROID (guasti 22/11, suoni 25/11) — volume generale × «Suoni del monitor»
- (void)faultChirp;         // «cip» breve e acuto del dispositivo SPENTO con un malfunzionamento
- (void)txProgress;         // trasmissione in corso: due note «da modem» (una volta al secondo)
- (void)txDone;             // trasmissione completata: tre note che salgono
- (void)rxChime;            // risposta della centrale: doppio «din-don»
- (void)errorBuzz;          // errore (es. CARICA senza piastre/cavo): due note basse e ruvide

@end
