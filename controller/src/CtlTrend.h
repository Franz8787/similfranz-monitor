// similFranz Controller — trend dei parametri (passo 60 s): grafico, righe di tabella, riepilogo degli allarmi.
// Portato da CtlMancanti.kt (Android): usati dal pannello «Avanzate» (CtlMancanti), dal piano di debriefing e dal PDF.
#import <UIKit/UIKit.h>

// grafico in tre fasce: FC e PA · SpO₂ · FR ed EtCO₂
@interface CtlTrendGraph : UIView
@property (nonatomic, copy) NSArray<NSDictionary *> *rows;      // campioni {t, hr, art_s, art_d, art_m, nibp_s, nibp_d, nibp_new, spo2, rr, etco2, temp, cvp}
@end
NSArray<NSString *> *CtlTrendCols(void);                         // intestazioni della tabella
NSArray<NSString *> *CtlTrendTableText(NSArray<NSDictionary *> *rows);   // una riga per campione, colonne separate da \t
NSString *CtlAlarmSummaryText(NSDictionary *alarms);             // riassunto degli allarmi della sessione
