// similFranz Monitor — «Sala» in diretta (porting di SFLiveCam.kt del monitor Android, 04/12/2026).
// Fotocamera FRONTALE del monitor come MJPEG (GET /api/v1/live/video, multipart/x-mixed-replace) e microfono come PCM
// 16 bit mono 16 kHz little-endian (GET /api/v1/live/audio). SOLO DIRETTA: niente viene salvato su disco; in memoria
// restano solo l'ultimo fotogramma e al massimo 1 s di audio, che spariscono alla chiusura.
// - Fotocamera e microfono si aprono solo quando un controller autorizzato (PIN + posto di comando) apre il flusso e si
//   chiudono 2 s dopo che l'ultimo flusso finisce (controller che chiude, che non legge più, rete caduta, controller che
//   perde il comando) o alla scadenza di 10 min (il controller riapre da solo).
// - Mentre sono accesi il monitor DEVE mostrare «● IN DIRETTA»: onIndicator / SFLiveCamIndicatorNotification
//   (oppure la vista pronta SFLiveBadge).
// - iPad mini 1 (A5, 512 MB): 320×240 di serie (640×480 solo con ?size=640), al massimo 8 fps (scende da sola se la CPU
//   non regge), JPEG qualità 0,6, code a priorità bassa fuori dalla coda dell'HTTP. «Solo audio»: impostazione
//   sala_solo_audio (NSUserDefaults) o automatico se il video pesa troppo.
// Collegamento al server: vedi INVENTARIO_porting/SALA_IPAD.md (LocalHTTPServer deve saper mandare risposte in streaming).
#import <UIKit/UIKit.h>
#import "LocalHTTPServer.h"

/// Notifica sul main thread quando cambia l'avviso: userInfo @{@"camera": @(BOOL), @"mic": @(BOOL)}.
extern NSString *const SFLiveCamIndicatorNotification;
/// NSUserDefaults (BOOL): YES = la Sala manda solo l'audio (video spento: 409 "audio_only").
extern NSString *const SFLiveCamAudioOnlyKey;

/// Scrive un pezzo del flusso sul socket. Ritorna NO se il client non c'è più (il flusso finisce).
typedef BOOL (^SFLiveWrite)(NSData *chunk);
/// Corpo di un flusso: va chiamato UNA volta, su una coda dedicata a priorità bassa (MAI la coda dell'HTTP),
/// dopo aver mandato l'intestazione della risposta. Ritorna quando il flusso è finito.
typedef void (^SFLiveBody)(SFLiveWrite write);

@interface SFLiveCam : NSObject

+ (instancetype)shared;

/// main thread: (fotocamera accesa, microfono acceso). Anche come notifica SFLiveCamIndicatorNotification.
@property (nonatomic, copy) void (^onIndicator)(BOOL camera, BOOL mic);

/// Da chiamare sulla coda dell'HTTP dopo PIN + posto di comando (come checkAuth/checkControl di APIController).
/// kind = @"video" | @"audio" | @"status"; query = parte dopo «?» (es. @"size=640"); allowed() viene richiamata
/// durante il flusso, al massimo una volta al secondo: NO = chi guarda non comanda più e il flusso si chiude.
/// Ritorna sempre una risposta. Se *body non è nil la risposta è un FLUSSO: il server manda l'intestazione SENZA
/// Content-Length (Connection: close) e poi esegue *body fuori dalla sua coda. Se *body è nil è una risposta normale.
- (SLHTTPResponse *)responseForKind:(NSString *)kind query:(NSString *)query
                            allowed:(BOOL (^)(void))allowed body:(SFLiveBody *)body;

/// Chiusura/sospensione dell'app: spegne subito fotocamera e microfono (i flussi aperti finiscono entro 0,5 s).
- (void)stopAll;

/// Contatori per la verifica (fps, CPU, byte): gli stessi di GET /api/v1/live/status.
- (NSDictionary *)status;

@end

/// Avviso pronto «● IN DIRETTA» (96×29 pt, angolo in alto a destra della vista data), sopra tutto, senza tocchi.
/// Uso: SFLiveBadge *b = [SFLiveBadge badgeInView:root]; [SFLiveCam shared].onIndicator = ^(BOOL c, BOOL m){ [b showCamera:c mic:m]; };
@interface SFLiveBadge : UIView
+ (instancetype)badgeInView:(UIView *)root;
- (void)showCamera:(BOOL)camera mic:(BOOL)mic;
@end
