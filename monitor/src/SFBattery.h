// similFranz Monitor — batteria del tablet UGUALE in tutti i layout (porting di SFBattery.kt, Android 21-22/11).
// Icona con riempimento proporzionale alla carica, colore secondo il livello (verde > 40 %, giallo 20–40 %, rosso < 20 %),
// fulmine in carica; spina di rete disegnata (mai emoji) accanto all'icona quando il tablet è sull'alimentatore.
// Batteria SIMULATA dei malfunzionamenti (battery_low / battery_replace / battery_dead) al posto di quella vera.
#import <UIKit/UIKit.h>
@class SLSnapshot;

typedef struct { float level; BOOL charging; } SFBatteryState;     // level 0…1, -1 = sconosciuto

SFBatteryState SFBatteryRead(void);                 // UIDevice, letto al più ogni 2 s
UIColor *SFBatteryColor(float level);
BOOL SFBatterySimFor(SLSnapshot *s, SFBatteryState *out);   // YES = guasto simulato della batteria (out = stato simulato)

@interface SFBatteryIcon : UIView                    // corpo, polo, riempimento colorato, fulmine in carica
@property (nonatomic, strong) UIColor *outline;      // colore del bordo (stile del layout)
- (instancetype)initWithFrame:(CGRect)frame outline:(UIColor *)outline;
- (void)update:(SFBatteryState)s;                    // ridisegna solo se cambia
@end

@interface SFMainsPlug : UIView                      // spina di rete (disegnata)
@property (nonatomic, strong) UIColor *color;
- (instancetype)initWithFrame:(CGRect)frame color:(UIColor *)color;
@end

// Indicatore completo: [spina di rete se in carica] icona + percentuale nel colore e carattere del layout.
// stacked = percentuale sotto l'icona; align = lato a cui si appoggia (NSTextAlignmentLeft/Right/Center).
@interface SFBatteryBadge : UIView
@property (nonatomic, readonly) SFBatteryIcon *icon;
@property (nonatomic, readonly) UILabel *pct;
- (instancetype)initWithFrame:(CGRect)frame textColor:(UIColor *)tc font:(UIFont *)font iconH:(CGFloat)iconH mains:(BOOL)mains
                      stacked:(BOOL)stacked align:(NSTextAlignment)align outline:(UIColor *)outline;
- (void)update:(SLSnapshot *)s;                      // nel giro lento del layout; aggiorna solo se cambia
@end
