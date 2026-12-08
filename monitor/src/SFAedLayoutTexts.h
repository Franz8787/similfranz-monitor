// Portato da GalaxyTabActive2_Monitor/SimilFranz_Monitor_Android/app/src/main/java/it/simulafranz/monitor/AltLayout.kt (object SFAedLayoutTexts) — back-port 04/12/2026
// ANDROID (layout DAE alcuni dispositivi e alcuni dispositivi 22/11): testi dei layout aggiunti dopo, senza una colonna nelle tabelle di AltLayout.h.
// La vista del layout registra le sue traduzioni (frase del cuore -> frase del dispositivo; nil = nessuna traduzione,
// "" = il dispositivo non lo dice) e se il metronomo RCP del DAE suona. Valgono solo quando quel layout è attivo.
// Uso (solo main thread): [SFAedLayoutTexts voice][@"id_layout"] = [^NSString *(NSString *v){ … } copy];
#import <Foundation/Foundation.h>

typedef NSString *(^SFAedTextMap)(NSString *text);
typedef BOOL (^SFAedMetronome)(void);

@interface SFAedLayoutTexts : NSObject
+ (NSMutableDictionary<NSString *, SFAedTextMap> *)screen;      // layout -> testo a schermo
+ (NSMutableDictionary<NSString *, SFAedTextMap> *)voice;       // layout -> frase detta
+ (NSMutableDictionary<NSString *, SFAedMetronome> *)metronome; // layout -> il metronomo RCP suona
+ (BOOL)metronomeOn:(NSString *)layout;                         // nil o non registrato = YES
@end
