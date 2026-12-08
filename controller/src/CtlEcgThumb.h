// similFranz Controller — miniature delle morfologie ECG (pannello «Morfologia ECG»): per ogni voce una traccia schematica nella
// derivazione dove l'alterazione si riconosce (una o due derivazioni affiancate, con la sigla), oppure una striscia di ritmo per i
// blocchi AV. Disegni didattici calcolati (somma di gaussiane + tratto ST). Portato da CtlEcgThumb.kt (Android, 30/11).
#import <UIKit/UIKit.h>

@interface CtlEcgThumbSpec : NSObject
@property (nonatomic, readonly) UIImage *image;
@property (nonatomic, readonly) NSArray<NSArray *> *labels;      // @[sigla, @(posizione 0…1)]
@end

// miniatura w x h della voce (gruppo «st», «bbb», «av_block», «extra» + valore); nil se non c'è un disegno. In memoria (si calcola una volta).
CtlEcgThumbSpec *CtlEcgThumb(NSString *group, NSString *value, CGFloat w, CGFloat h);
