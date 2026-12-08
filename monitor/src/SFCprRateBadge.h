// 05/12 metronomo del docente: indicatore RCP generico (frequenza + barra 100–120) per i layout SENZA un feedback RCP proprio,
// solo se il docente lo ha chiesto (stato cpr_rate_display) e con le compressioni in corso. Sobrio, senza nomi di marca.
#import <UIKit/UIKit.h>
@class SLSnapshot;
@interface SFCprRateBadge : UIView
- (void)updateWithSnapshot:(SLSnapshot *)s;          // si mostra / nasconde da solo
@end
